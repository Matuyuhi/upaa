// Temporary: how often opening a terminal fails while others close, at which step, and with which errno (#527).
#include <errno.h>
#include <fcntl.h>
#include <glob.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <util.h>

enum { OPENPT, GRANT, UNLOCK, NAME, SLAVE, FORK, STEPS };
static const char *const step_names[] = {"posix_openpt", "grantpt", "unlockpt", "ptsname", "open slave", "fork"};
enum { ERRNOS = 128, FOLLOW_MS = 100 };
struct tally {
    long tries, failed, by[STEPS][ERRNOS], later, never;
    int most_tries;
    double longest_ms;
};
static volatile int now_at = -1;
static volatile long progress;

static double ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

static void *watchdog(void *unused) {
    (void)unused;
    long seen = -1;
    for (;;) {
        sleep(20);
        if (progress == seen) {
            printf("STUCK for 20 seconds, last in %s\n", now_at < 0 ? "?" : step_names[now_at]);
            fflush(stdout);
            _exit(3);
        }
        seen = progress;
    }
}

// openpty's steps, in its order (Libc util/pty.c).
static int open_pair(struct tally *t, int *master, int *slave) {
    char name[128] = "";
    int step, err;
    t->tries++;
    progress++;
    *master = -1;
    now_at = step = OPENPT;
    if ((*master = posix_openpt(O_RDWR | O_NOCTTY)) < 0) goto fail;
    now_at = step = GRANT;
    if (grantpt(*master) != 0) goto fail;
    now_at = step = UNLOCK;
    if (unlockpt(*master) != 0) goto fail;
    now_at = step = NAME;
    if (ptsname_r(*master, name, sizeof name) != 0) goto fail;
    now_at = step = SLAVE;
    if ((*slave = open(name, O_RDWR | O_NOCTTY)) < 0) goto fail;
    return 0;
fail:
    err = errno;
    t->failed++;
    t->by[step][err < ERRNOS ? err : 0]++;
    if (t->failed <= 3) printf("    failed: %s: %s (%d), %s\n", step_names[step], strerror(err), err, name);
    if (*master >= 0) {
        if (step == NAME || step == SLAVE) {
            // Whether the slave's file is only late.
            int ok = 0;
            char again[128] = "";
            ioctl(*master, TIOCPTYGNAME, again);
            for (int i = 0; i < FOLLOW_MS && !ok; i++) {
                struct stat s;
                int fd = stat(again, &s) == 0 ? open(again, O_RDWR | O_NOCTTY) : -1;
                if (fd >= 0) { ok = 1; close(fd); if (t->failed <= 3) printf("    %s opened %d ms later\n", again, i); }
                else usleep(1000);
            }
            if (ok) t->later++; else t->never++;
        }
        close(*master);
    }
    errno = err;
    return -1;
}

// Tries until it opens, and notes how many tries and how long that took.
static int open_again(struct tally *t, int *master, int *slave) {
    double start = ms();
    for (int n = 1; n <= 1000; n++) {
        if (open_pair(t, master, slave) == 0) {
            if (n > t->most_tries) t->most_tries = n;
            if (ms() - start > t->longest_ms) t->longest_ms = ms() - start;
            return 0;
        }
    }
    t->most_tries = 1001;
    return -1;
}

static void add(struct tally *to, const struct tally *t) {
    to->tries += t->tries; to->failed += t->failed; to->later += t->later; to->never += t->never;
    if (t->most_tries > to->most_tries) to->most_tries = t->most_tries;
    if (t->longest_ms > to->longest_ms) to->longest_ms = t->longest_ms;
    for (int s = 0; s < STEPS; s++) for (int e = 0; e < ERRNOS; e++) to->by[s][e] += t->by[s][e];
}

static void print(const char *what, const struct tally *t, double took) {
    printf("%-48s %7ld opens, %4ld failed, %.0f ms", what, t->tries, t->failed, took);
    if (t->failed) printf(", at most %d tries, opened after at most %.2f ms, slave later %ld, never %ld", t->most_tries, t->longest_ms, t->later, t->never);
    printf("\n");
    for (int s = 0; s < STEPS; s++) for (int e = 0; e < ERRNOS; e++)
        if (t->by[s][e]) printf("    %s: %s (%d): %ld\n", step_names[s], strerror(e), e, t->by[s][e]);
    fflush(stdout);
}

static size_t in_use(void) {
    glob_t g;
    size_t n = glob("/dev/ttys*", 0, NULL, &g) == 0 ? g.gl_pathc : 0;
    globfree(&g);
    return n;
}

// As upaa does: a child on the terminal, hung up at once, and the next one opened gap_us after that.
static void as_upaa(struct tally *t, int cycles, useconds_t gap_us, useconds_t life_us) {
    for (int i = 0; i < cycles; i++) {
        int m, s;
        if (open_again(t, &m, &s) != 0) return;
        now_at = FORK;
        pid_t pid = fork();
        if (pid < 0) { t->by[FORK][errno]++; t->failed++; close(m); close(s); continue; }
        if (pid == 0) {
            signal(SIGCHLD, SIG_DFL);
            close(m);
            login_tty(s);
            execl("/bin/sh", "sh", "-c", "exec cat", (char *)NULL);
            _exit(127);
        }
        close(s);
        if (life_us) usleep(life_us);
        kill(pid, SIGHUP);
        close(m);
        if (gap_us) usleep(gap_us);
    }
}

static int pair_cycles;
static void *pairs(void *arg) {
    struct tally *t = arg;
    for (int i = 0; i < pair_cycles; i++) {
        int m, s;
        if (open_again(t, &m, &s) != 0) break;
        close(m);
        close(s);
    }
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    signal(SIGCHLD, SIG_IGN); // reaped by the kernel
    int max = 0;
    size_t size = sizeof max;
    sysctlbyname("kern.tty.ptmx_max", &max, &size, NULL, 0);
    printf("ptmx_max %d, %zu terminals there\n", max, in_use());
    pthread_t dog;
    pthread_create(&dog, NULL, watchdog, NULL);
    char what[96];

    const useconds_t gaps[] = {0, 100, 200, 400, 800, 1600, 3200}, lives[] = {0, 3000};
    for (int l = 0; l < 2; l++) for (size_t g = 0; g < sizeof gaps / sizeof *gaps; g++) {
        struct tally t = {0};
        double start = ms();
        as_upaa(&t, 500, gaps[g], lives[l]);
        snprintf(what, sizeof what, "as upaa, child for %u us, next after %u us", lives[l], gaps[g]);
        print(what, &t, ms() - start);
    }
    for (int threads = 1; threads <= 4; threads *= 2) {
        struct tally each[4] = {0}, all = {0};
        pthread_t ids[4];
        pair_cycles = 4000;
        double start = ms();
        for (int i = 0; i < threads; i++) pthread_create(&ids[i], NULL, pairs, &each[i]);
        for (int i = 0; i < threads; i++) { pthread_join(ids[i], NULL); add(&all, &each[i]); }
        snprintf(what, sizeof what, "opened and closed, no child, %d threads", threads);
        print(what, &all, ms() - start);
    }
    {
        // Another program's terminals close meanwhile.
        pid_t other = fork();
        if (other == 0) {
            freopen("/dev/null", "w", stdout);
            struct tally t = {0};
            pair_cycles = 1 << 30;
            pairs(&t);
            _exit(0);
        }
        struct tally t = {0};
        double start = ms();
        for (int i = 0; i < 4000; i++) {
            int m, s;
            if (open_again(&t, &m, &s) != 0) break;
            close(m);
            close(s);
        }
        print("while another process opens and closes", &t, ms() - start);
        kill(other, SIGKILL);
    }
    {
        // One more held at a time, across the kernel's steps of 16.
        struct tally t = {0};
        double start = ms();
        for (int held = 0; held < 60; held++) {
            long before = t.failed;
            as_upaa(&t, 40, 0, 0);
            if (t.failed != before) printf("  %ld failed with %zu terminals there\n", t.failed - before, in_use());
            int m, s;
            if (open_again(&t, &m, &s) != 0) break;
        }
        print("as upaa, with 0 to 59 others open", &t, ms() - start);
    }
    return 0;
}
