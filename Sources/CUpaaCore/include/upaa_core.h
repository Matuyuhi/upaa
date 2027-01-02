// Functions exported by the Zig side (core/src/root.zig). Change both files together.
#ifndef UPAA_CORE_H
#define UPAA_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// upaa's own version (form "0.1.0"). The value comes from .version in build.zig.zon.
const char *upaa_version(void);
// true if candidate (form "v0.2.0" or "0.2.0") is newer than the current version. false if it cannot be parsed.
bool upaa_version_is_newer(const char *candidate);

// Config file (key = value lines, Ghostty's keys and color syntax)

typedef struct UpaaConfig UpaaConfig;

// A line that could not be read. The app words it, in the user's language.
typedef struct {
    uint32_t line;
    // Where the line's key is in the text passed to upaa_config_new, in bytes. Empty for UPAA_CONFIG_NOT_KEY_VALUE.
    uint32_t key_start;
    uint32_t key_len;
    uint8_t kind;
} UpaaConfigProblem;
enum { UPAA_CONFIG_NOT_KEY_VALUE = 0, UPAA_CONFIG_UNKNOWN_KEY = 1, UPAA_CONFIG_INVALID_VALUE = 2 };
// language: the app's text follows the Mac's language, or is English or Japanese.
enum { UPAA_LANGUAGE_SYSTEM = 0, UPAA_LANGUAGE_EN = 1, UPAA_LANGUAGE_JA = 2 };
// appearance: the app follows the Mac's light or dark mode, or is always light or dark.
enum { UPAA_APPEARANCE_SYSTEM = 0, UPAA_APPEARANCE_LIGHT = 1, UPAA_APPEARANCE_DARK = 2 };
// macos-option-as-alt: no Option key types as Alt, both do, or only the left or the right one.
enum { UPAA_OPTION_AS_ALT_FALSE = 0, UPAA_OPTION_AS_ALT_TRUE = 1, UPAA_OPTION_AS_ALT_LEFT = 2, UPAA_OPTION_AS_ALT_RIGHT = 3 };
// A key bound to an action (keybind).
typedef struct {
    // The action's name, as in a keybind line (new_split:right). NUL-terminated. Static.
    const char *action;
    // A character, or AppKit's code for a key that has none (NSUpArrowFunctionKey and the like), as a menu item's key
    // equivalent. A letter is lowercase, with its Shift in mods.
    uint32_t key;
    // UPAA_MOD_* values added together.
    uint8_t mods;
} UpaaKeybind;

typedef struct {
    // The font, then its fallbacks, one per line (one font-family line each). NUL-terminated. Valid while the config lives.
    const char *font_family;
    // Points.
    double font_size;
    // How much the window's ground (the default background color and the gradient under it) covers what is behind
    // the window (0 to 1).
    double background_opacity;
    // How much of the gradient shows through the default background color (0 to 1), while background_opacity is
    // below 1; 0 is the plain color.
    double background_gradient;
    // Cells.
    uint16_t window_width;
    uint16_t window_height;
    // Whether the axolotl is drawn behind the text.
    bool mascot;
    // The lines that could not be read, as many as fit. Valid while the config lives.
    const UpaaConfigProblem *problems;
    size_t problem_count;
    // Whether the app opens the socket that the upaa command reaches it through from a pane.
    bool remote_control;
    // Whether the app checks once a day for a newer release (auto-update = check).
    bool auto_update;
    // Whether the file names a foreground or a background, instead of following light and dark mode.
    bool custom_colors;
    // How many days a closed tab's screen is kept on disk (closed-tab-retention); 0 keeps none on disk.
    uint16_t closed_tab_days;
    // The bundle identifier of the app the Changes panel opens files in; empty when none is chosen (DefaultOpening.swift).
    // NUL-terminated. Valid while the config lives.
    const char *editor;
    // UPAA_LANGUAGE_*, applied when the app opens.
    uint8_t language;
    // UPAA_APPEARANCE_*. A background the file names still sets the terminal windows' mode.
    uint8_t appearance;
    // The domains whose links open without asking, subdomains included, one per line (link-trusted-domain).
    // NUL-terminated. Valid while the config lives.
    const char *link_trusted_domains;
    // UPAA_OPTION_AS_ALT_*: which Option keys type as Alt (UpaaKeyEvent's option_as_alt).
    uint8_t option_as_alt;
    // Whether claude started in a pane loads upaa's Claude Code plugin (claude-plugin = true).
    bool claude_plugin;
    // Whether the windows have the right panel's changes and links, and the AI tools' usage (changes-panel,
    // links-panel, usage-panel).
    bool changes_panel;
    bool links_panel;
    bool usage_panel;
    // Whether upaa works with Claude Code: its state in the panes, the Claude tabs and sessions, the plugin (claude).
    bool claude;
    // The keys bound to actions (the defaults, then keybind lines), an action's first key first. Valid while the
    // config lives.
    const UpaaKeybind *keybinds;
    size_t keybind_count;
    // Whether the mascot tells the time on the hour in a bubble (mascot-chime = true).
    bool mascot_chime;
    // Whether a program's notification that arrives while upaa is behind other apps goes to macOS's notifications
    // (notifications = true).
    bool notifications;
    // Whether the Mac is kept from sleeping by itself while Claude Code works in a pane (claude-keep-awake = false).
    bool claude_keep_awake;
    // Whether Secure Keyboard Entry turns on by itself while a program asks for a password (macos-auto-secure-input = true).
    bool auto_secure_input;
    // Whether a tab not looked at says how a long command ended (notify-on-command-finish = unfocused).
    bool notify_command_finish;
    // Whether the tabs are grouped by the git repository they are in (tabs-by-project = true).
    bool tabs_by_project;
    // Whether the last command's output has a button that puts it into a Claude Code beside it (claude-output-button = true).
    bool claude_output_button;
    // Whether a line under an ssh command says that it is set up to log in with a key on a short curve (ssh-key-warning = true).
    bool ssh_key_warning;
} UpaaConfigValues;

// The colors a terminal gets, as 0xRRGGBB.
typedef struct {
    uint32_t foreground;
    uint32_t background;
    uint32_t palette[256];
} UpaaConfigColors;

// Reads the text of the config file (UTF-8). Settings it does not name keep their defaults. NULL only when out of memory.
UpaaConfig *upaa_config_new(const uint8_t *text, size_t len);
void upaa_config_free(UpaaConfig *config);
UpaaConfigValues upaa_config_values(const UpaaConfig *config);
// The terminal's default background in light or dark mode, as 0xRRGGBB.
uint32_t upaa_config_background(const UpaaConfig *config, bool dark);
// The colors a terminal gets in light or dark mode: config's, and design A3's where it names none. false when they cannot be
// read.
bool upaa_config_colors(const UpaaConfig *config, bool dark, UpaaConfigColors *out);

// Link check before a link opens (core/src/link/Check.zig)

// What opening the link takes: nothing (a trusted domain), asking first (a domain not trusted yet), a warning (reason),
// or nothing at all (reason).
enum { UPAA_LINK_OPEN = 0, UPAA_LINK_ASK = 1, UPAA_LINK_WARN = 2, UPAA_LINK_REFUSE = 3 };
enum {
    UPAA_LINK_REASON_NONE = 0,
    // Not an address, or one without a host.
    UPAA_LINK_REASON_MALFORMED = 1,
    // Not http or https.
    UPAA_LINK_REASON_SCHEME = 2,
    // Something before @ that can read as the host.
    UPAA_LINK_REASON_USERINFO = 3,
    // An international domain name.
    UPAA_LINK_REASON_IDN = 4,
    // A host that reads like a trusted domain without being it (trusted).
    UPAA_LINK_REASON_LOOK_ALIKE = 5,
};
// host_capacity and unicode_capacity in core/src/link/Check.zig.
enum { UPAA_LINK_HOST_CAPACITY = 256, UPAA_LINK_UNICODE_CAPACITY = 1024 };
typedef struct {
    uint8_t verdict;
    uint8_t reason;
    bool plain_http;
    bool ip_address;
    // The host trust is kept for: lowercase, without a trailing dot or a www. in front. NUL-terminated.
    char host[UPAA_LINK_HOST_CAPACITY];
    // The host's Unicode form when it is an international domain name, else empty. NUL-terminated.
    char unicode[UPAA_LINK_UNICODE_CAPACITY];
    // The trusted domain: the line of the list that covers the host (UPAA_LINK_OPEN), or the domain the host looks like
    // (UPAA_LINK_REASON_LOOK_ALIKE); else empty. NUL-terminated.
    char trusted[UPAA_LINK_HOST_CAPACITY];
} UpaaLinkCheck;
// Checks url (UTF-8, len bytes) against config's trusted domains. Nothing is looked up on the network.
void upaa_link_check(const UpaaConfig *config, const uint8_t *url, size_t len, UpaaLinkCheck *out);

// Terminal session (bundles the PTY, the shell, and the libghostty-vt terminal)

typedef struct UpaaSession UpaaSession;

// All are called from the Zig read thread.
typedef struct {
    void *userdata;
    // The screen changed. The next call does not come until upaa_session_take_dirty is called.
    void (*on_wakeup)(void *userdata);
    // The child process exited.
    void (*on_exit)(void *userdata);
    // The program set the title (OSC 0 or 2). Read it with upaa_session_title.
    void (*on_title)(void *userdata);
    // The program rang the bell (BEL).
    void (*on_bell)(void *userdata);
    // The program copied text (UTF-8, len bytes) for the system clipboard (OSC 52, as programs on the far side of ssh
    // do). text is valid only during the call.
    void (*on_copy)(void *userdata, const uint8_t *text, size_t len);
    // The program sent a notification (OSC 9, or OSC 777 with a title): its title, title_len 0 without one, and its
    // body, in UTF-8, valid only during the call.
    void (*on_notify)(void *userdata, const uint8_t *title, size_t title_len, const uint8_t *body, size_t body_len);
    // The program reported how far along it is (OSC 9;4): progress is UPAA_PROGRESS_*, percent 0 to 100, or -1 when
    // it gave none.
    void (*on_progress)(void *userdata, uint8_t progress, int8_t percent);
    // The program asks what the clipboard holds (OSC 52 with "?", as Neovim's "+p does on the far side of ssh) and
    // waits: ask the user, then call upaa_session_answer_clipboard_read. The next call comes only after that answer;
    // a read that comes before it gets an empty clipboard.
    void (*on_clipboard_read)(void *userdata);
    // The program said what it is doing (OSC 7501, as Claude Code does): status is UPAA_STATUS_*, need UPAA_NEED_*
    // (what it needs while blocked), app its name and message its one line for people, in UTF-8 (each len 0 without
    // one), valid only during the call. UPAA_STATUS_CLEAR takes the report off: the program's own, or the shell's
    // next prompt.
    void (*on_status)(void *userdata, uint8_t status, uint8_t need, const uint8_t *app, size_t app_len,
                      const uint8_t *message, size_t message_len);
    // A command typed at the shell's prompt ended, in zsh and fish: what was typed (UTF-8, its start when it is long),
    // valid only during the call, its exit code and how long it ran. Or one started: typed is NULL then.
    void (*on_command)(void *userdata, const uint8_t *typed, size_t typed_len, int32_t code, uint64_t ran_ms);
} UpaaSessionCallbacks;

// What a program reports of its progress: none takes the report off, busy has no percentage.
enum {
    UPAA_PROGRESS_NONE = 0,
    UPAA_PROGRESS_PERCENT = 1,
    UPAA_PROGRESS_FAILED = 2,
    UPAA_PROGRESS_BUSY = 3,
    UPAA_PROGRESS_PAUSED = 4,
};

// What a program says it is doing. Same values as Status in core/src/term/Status.zig.
enum {
    UPAA_STATUS_IDLE = 0,
    UPAA_STATUS_WORKING = 1,
    UPAA_STATUS_DONE = 2,
    UPAA_STATUS_BLOCKED = 3,
    UPAA_STATUS_FAILED = 4,
    UPAA_STATUS_CLEAR = 5,
};

// What a blocked program needs from the user. Same values as Need in core/src/term/Need.zig.
enum {
    UPAA_NEED_UNSAID = 0,
    UPAA_NEED_PERMISSION = 1,
    UPAA_NEED_ANSWER = 2,
    UPAA_NEED_LOGIN = 3,
};

// Why a session could not start: as many terminals are open, in all apps together, as macOS allows, or upaa has as many
// files open as it may. Same values as StartFailure in core/src/term/StartFailure.zig.
enum { UPAA_START_OTHER = 0, UPAA_START_NO_TERMINALS = 1, UPAA_START_TOO_MANY_FILES = 2 };

// If command is NULL, starts the login shell; otherwise starts /bin/sh -c command. cwd NULL starts in the home
// directory (login shell) or the current one (command). integration_dir is the directory with upaa's startup files for
// zsh and fish (Resources/shell-integration), used when the login shell is one of them; NULL starts it as it is.
// screen is output shown before the shell's, as VT sequences (upaa_session_history's, for a closed tab opened again),
// screen_len bytes; NULL for none. Returns NULL on failure, with the reason (UPAA_START_*) in failure, which can be NULL.
// The colors are libghostty-vt's until upaa_session_set_colors.
UpaaSession *upaa_session_new(uint16_t cols, uint16_t rows, const char *command, const char *cwd, const char *integration_dir,
                              const uint8_t *screen, size_t screen_len, const UpaaSessionCallbacks *callbacks,
                              uint8_t *failure);
// Sets the default colors for light or dark mode: config's, and design A3's where it names none (config NULL: all A3's).
// config can be freed afterwards.
void upaa_session_set_colors(UpaaSession *session, const UpaaConfig *config, bool dark);
void upaa_session_free(UpaaSession *session);
void upaa_session_write(UpaaSession *session, const uint8_t *data, size_t len);
// A key was pressed once (and released).
typedef struct {
    // macOS virtual key code (NSEvent.keyCode).
    uint16_t key_code;
    // UPAA_KEY_RELEASE / PRESS / REPEAT
    uint8_t action;
    // UPAA_MOD_* values added together.
    uint8_t mods;
    // The character produced by the same key without modifiers. 0 if unknown.
    uint32_t unshifted_codepoint;
    // Characters this key inputs (UTF-8). NULL if none.
    const uint8_t *text;
    size_t text_len;
    // Option types as Alt in this press (macos-option-as-alt): text is the key's without Option, and ESC goes before it.
    bool option_as_alt;
} UpaaKeyEvent;

enum { UPAA_KEY_RELEASE = 0, UPAA_KEY_PRESS = 1, UPAA_KEY_REPEAT = 2 };
enum { UPAA_MOD_SHIFT = 1 << 0, UPAA_MOD_CTRL = 1 << 1, UPAA_MOD_ALT = 1 << 2, UPAA_MOD_SUPER = 1 << 3 };

// A mouse event, for selecting text or for reporting to the program.
typedef struct {
    // UPAA_POINTER_*
    uint8_t kind;
    // GhosttyMouseButton (1 left, 2 right, 3 middle, 4 to 7 wheel up, down, left, right, 8 back,
    // 9 forward), or 0 for a drag with none held, which is the pointer moving. Only used for reporting.
    uint8_t button;
    // UPAA_MOD_* added together. Only used for reporting.
    uint8_t mods;
    // Option held: select a rectangle instead of running text.
    bool rectangle;
    // Position in drawable pixels from the top-left of the view.
    double x;
    double y;
    // Monotonic event time, and the longest gap and distance (pixels) between clicks that still count as a double or triple click.
    uint64_t time_ns;
    uint64_t repeat_interval_ns;
    double repeat_distance;
    uint32_t cols;
    uint32_t rows;
    uint32_t cell_width;
    uint32_t cell_height;
    uint32_t padding_left;
    uint32_t padding_top;
    uint32_t padding_right;
    uint32_t padding_bottom;
    // Size of the whole view in pixels. Dragging past the top or bottom asks for autoscroll.
    uint32_t screen_width;
    uint32_t screen_height;
} UpaaPointer;

enum { UPAA_POINTER_PRESS = 0, UPAA_POINTER_DRAG = 1, UPAA_POINTER_RELEASE = 2, UPAA_POINTER_AUTOSCROLL = 3, UPAA_POINTER_EXTEND = 4 };

// Feeds a mouse event to text selection and makes the result the terminal's selection.
// Returns the autoscroll direction a drag asks for (0 none, 1 up, 2 down); send UPAA_POINTER_AUTOSCROLL from a timer while it is not 0.
// UPAA_POINTER_EXTEND, in place of a press, moves the end of the selection nearer to the pointer there, and drags go on from it.
uint8_t upaa_session_select(UpaaSession *session, const UpaaPointer *pointer);
// Selects from one cell in view to another, with both.
void upaa_session_select_cells(UpaaSession *session, uint16_t first_col, uint32_t first_row, uint16_t last_col, uint32_t last_row);
void upaa_session_select_all(UpaaSession *session);
void upaa_session_select_none(UpaaSession *session);
// Starts the find bar's search through the screen and the scrollback for needle (UTF-8; ASCII letters match either
// case) and selects the newest match. A needle that matches the same way as the last one keeps its results. An empty
// needle ends the search. While it runs, upaa_renderer_frame marks the matches in view.
void upaa_session_find(UpaaSession *session, const uint8_t *needle, size_t len);
// Selects the next older match (the next newer one with back), wrapping around, and scrolls to it if it is out of view.
void upaa_session_find_next(UpaaSession *session, bool back);
// How many matches the search has found so far. selected gets the selected one's place counted from the newest (1),
// or 0 if none is selected.
size_t upaa_session_find_count(UpaaSession *session, size_t *selected);
// The selected text (UTF-8). Returns the full length (0 if nothing is selected); anything beyond cap is truncated. -1 on failure.
ptrdiff_t upaa_session_selection_text(UpaaSession *session, uint8_t *out, size_t cap);
enum { UPAA_PASTE_PASTED = 0, UPAA_PASTE_REJECTED = 1, UPAA_PASTE_FAILED = 2 };
// Whether the program asked for mouse events (vim with mouse=a, htop, ...). If so, send clicks, movement and the wheel to
// upaa_session_report_mouse instead of selecting and scrolling, unless Shift is held.
bool upaa_session_wants_mouse(UpaaSession *session);
// Sends a mouse event to the program in the format it asked for. A wheel step is a press of button 4 (up), 5 (down),
// 6 (left) or 7 (right). Movement goes only to a program that asked for it, once for each cell.
void upaa_session_report_mouse(UpaaSession *session, const UpaaPointer *pointer);
// Tells the program that the pane took the keyboard (gained) or gave it up, if it asked to be told (DEC mode 1004).
void upaa_session_report_focus(UpaaSession *session, bool gained);
// What may be a web address or the line of a file under the pointer (UTF-8): the target of a hyperlink (OSC 8) there, or
// else the word there, wrapped lines joined. Returns the full length (0 for nothing); anything beyond cap is truncated. With too small a cap
// the length can be more than a call with room for it then writes. at gets the byte of the word that the pointer is on, or
// the length for a hyperlink, all of which it is on, and for a word that does not fit in cap; it is left alone for nothing.
size_t upaa_session_link_at(UpaaSession *session, const UpaaPointer *pointer, uint8_t *out, size_t cap, size_t *at);
// Whether any text is selected, without writing it out as upaa_session_selection_text does.
bool upaa_session_has_selection(UpaaSession *session);
// What Look Up (a force click or a three-finger tap) shows for the pointer (UTF-8): the selected text when the pointer is
// on it and it lies on one row in view, or else the word there, wrapped lines joined. Returns the full length (0 for nothing); anything beyond cap is
// truncated. col and row get the viewport cell where the text begins (the pointer's when it begins above the view).
size_t upaa_session_look_up(UpaaSession *session, const UpaaPointer *pointer, uint8_t *out, size_t cap, uint16_t *col,
                            uint32_t *row);
// Underlines address (UTF-8), the part found in upaa_session_link_at's text, where it is under the pointer, until the next
// call; a NULL pointer, or an address not there, takes it off. Returns whether what is underlined changed.
bool upaa_session_underline_link(UpaaSession *session, const UpaaPointer *pointer, const uint8_t *address, size_t len);
// Pastes text into the shell, framed for the terminal's current mode (bracketed paste when the program asks for it).
// Returns UPAA_PASTE_REJECTED for text that could run a command by itself (such as a line break outside bracketed
// paste) unless allow_unsafe; ask the user, then call again with allow_unsafe. An empty text sends an empty bracketed
// paste, or nothing when the program did not ask for that.
uint8_t upaa_session_paste(UpaaSession *session, const uint8_t *text, size_t len, bool allow_unsafe);
// Answers the clipboard read on_clipboard_read asked about: with text (UTF-8, len bytes) when the user lets the
// program read it, with an empty clipboard when text is NULL. Does nothing when no read waits.
void upaa_session_answer_clipboard_read(UpaaSession *session, const uint8_t *text, size_t len);
// What upaa_session_scroll's amount counts: rows or shell prompts (up is negative), the top or bottom (amount unused),
// or the row to put at the top of the view, counted from the top of the scrollback (UpaaFrame's scroll_top).
// Rows of the wheel are rows, except in a full-screen program (the alternate screen) that does not ask for the mouse:
// it gets an up or down key for each, unless it turned that off (DEC mode 1007).
enum {
    UPAA_SCROLL_ROWS = 0,
    UPAA_SCROLL_PROMPTS = 1,
    UPAA_SCROLL_TOP = 2,
    UPAA_SCROLL_BOTTOM = 3,
    UPAA_SCROLL_ROW = 4,
    UPAA_SCROLL_WHEEL = 5,
};
// Moves the view through the scrollback (by is a UPAA_SCROLL_* value). Writing input moves it back to the bottom.
// By prompts needs the shell to mark them (OSC 133, as upaa's zsh and fish startup files do); without one it does nothing.
void upaa_session_scroll(UpaaSession *session, uint8_t by, ptrdiff_t amount);
// Erases the screen and the scrollback, and has the shell draw its prompt again when the cursor is at one; away from a
// marked prompt it takes away only the rows above the cursor, so the cursor's row stays at the top. Does nothing while
// a full-screen program shows the alternate screen, or while a sequence from the program is only partly read (it would
// break it); returns whether it erased. With erase false it only returns whether it would.
bool upaa_session_clear(UpaaSession *session, bool erase);
// Converts key input into a byte sequence matching the terminal's current mode and sends it to the shell.
void upaa_session_key(UpaaSession *session, const UpaaKeyEvent *event);
void upaa_session_resize(UpaaSession *session, uint16_t cols, uint16_t rows, uint32_t cell_width_px, uint32_t cell_height_px);
bool upaa_session_take_dirty(UpaaSession *session);
// How many bytes the program has sent since the session started. While it stays the same, the program is silent.
uint64_t upaa_session_received(UpaaSession *session);
// The shell's current directory, read from the kernel. Returns its length; 0 if unknown or longer than cap.
size_t upaa_session_cwd(UpaaSession *session, uint8_t *out, size_t cap);
// The agent that the shell's ssh asks for keys (its SSH_AUTH_SOCK), as upaa's zsh and fish startup files report it before each
// command. Returns its length; 0 without one, or longer than cap.
size_t upaa_session_ssh_agent(UpaaSession *session, uint8_t *out, size_t cap);
// Writes a line of upaa's own, in the color of a warning, under the line of the command that runs. Only while the command has
// printed nothing and nothing was typed for it: a line written later would break the screen of what runs there. Returns
// whether it did. The line has no control characters.
bool upaa_session_warn(UpaaSession *session, const uint8_t *line, size_t len);
// The shell's process ID, which the upaa command names a pane by.
int32_t upaa_session_pid(UpaaSession *session);
// The process ID of the program in the terminal's foreground when it is not the shell, -1 while the shell has the
// terminal. Claude Code names its status file by it.
int32_t upaa_session_foreground(UpaaSession *session);
// The program in the terminal's foreground when it is not the shell. Returns its name's length (0 if the name cannot be
// read), -1 while the shell has the terminal.
ptrdiff_t upaa_session_running(UpaaSession *session, uint8_t *out, size_t cap);
// Whether the terminal hides what is typed, as while sudo or ssh asks for a password: it takes a line without showing it.
bool upaa_session_hides_input(UpaaSession *session);
// Whether the shell waits for a command at its prompt: not while it still starts or runs something. Never for a shell
// that takes whole lines there, as dash.
bool upaa_session_at_prompt(UpaaSession *session);
// The programs on the terminal other than the shell, in the foreground, background or stopped (as Terminal counts them
// before closing): each name followed by '\n', empty if it cannot be read. Returns the length written; names beyond cap
// are left out.
size_t upaa_session_programs(UpaaSession *session, uint8_t *out, size_t cap);
// The title the program set (UTF-8). Returns the full length (0 if none); anything beyond cap is truncated.
size_t upaa_session_title(UpaaSession *session, uint8_t *out, size_t cap);
// Plain text of the screen, with wrapped lines joined. The return value is the original length; anything beyond cap is
// truncated. -1 on failure.
ptrdiff_t upaa_session_plain_text(UpaaSession *session, uint8_t *out, size_t cap);
// The text printed since the last call (all of it on the first), as VT sequences with wrapped lines joined, for the
// links panel. On the alternate screen, that screen alone. Returns how many bytes it wrote; if more than cap, the start is
// left out.
size_t upaa_session_new_text(UpaaSession *session, uint8_t *out, size_t cap);
// The screen and the scrollback above it (on the alternate screen, that screen alone), as VT sequences with styles and
// hyperlinks and wrapped lines joined, to show again with upaa_session_new's screen. At most a few thousand rows from the
// bottom, and of those the whole lines from the end that fit in cap. Returns how many bytes it wrote.
size_t upaa_session_history(UpaaSession *session, uint8_t *out, size_t cap);

// What the shell's last command printed, or the one that runs so far, in zsh and fish.
typedef struct {
    // Another number for each command.
    uint64_t id;
    // Its first row, counted from the view's top; negative above it.
    int64_t top;
    uint32_t rows;
    // The command's exit code; no meaning while it runs.
    int32_t code;
    // Its start is left out of upaa_session_output_text: the scrollback no longer has it, or it is too long.
    bool cut;
    // What was typed is longer than what upaa_session_output_command gives.
    bool typed_cut;
} UpaaOutput;

// Whether there is one, and which: none while a command runs, after one that printed nothing, and once the screen was
// cleared.
bool upaa_session_output(UpaaSession *session, UpaaOutput *out);
// The same for the command that runs: none without one, and while it has printed nothing or shows a full-screen program.
// The id is the one that the output will have when the command ends, with more in it by then.
bool upaa_session_output_so_far(UpaaSession *session, UpaaOutput *out);
// The text of the output with this id, with wrapped lines joined. Returns the full length, 0 when it is neither the last
// one nor that of the command that runs; anything beyond cap is truncated.
size_t upaa_session_output_text(UpaaSession *session, uint64_t id, uint8_t *out, size_t cap);
// What was typed for the command that printed it, or its start (UTF-8). Returns the full length as above.
size_t upaa_session_output_command(UpaaSession *session, uint64_t id, uint8_t *out, size_t cap);

// Drawing (font, glyph atlas, cell data assembly)

typedef struct UpaaFont UpaaFont;
typedef struct UpaaRenderer UpaaRenderer;

typedef struct {
    uint32_t cell_width;
    uint32_t cell_height;
    uint32_t baseline;
    // From the top edge of the cell to the top edge of the underline, and the underline thickness.
    uint32_t underline_offset;
    uint32_t underline_thickness;
    // From the top edge of the cell to the top edge of the line through the text, as thick as the underline.
    uint32_t strikethrough_offset;
} UpaaMetrics;

// Data for one cell passed to Metal. Same layout as Cell in Shaders/terminal.metal (32 bytes).
typedef struct {
    uint16_t col;
    uint16_t row;
    // Position and size of the glyph in the atlas. Size 0 means there is nothing to draw.
    uint16_t glyph_x;
    uint16_t glyph_y;
    uint16_t glyph_width;
    uint16_t glyph_height;
    // From the top-left of the cell to the top-left of the glyph image.
    int16_t glyph_offset_x;
    int16_t glyph_offset_y;
    uint8_t fg[4];
    uint8_t bg[4];
    // The color of the underlines. With an alpha of 0 they have the foreground color.
    uint8_t underline_color[4];
    // UPAA_CELL_* values added together.
    uint32_t flags;
} UpaaCell;

// UPAA_CELL_UNDERLINE and the other underlines are drawn below the cell in underline_color.
// UPAA_CELL_WIDE_TAIL marks the right half of a wide character (not used for drawing).
// UPAA_CELL_CURSOR_* draw that edge of the cell in UpaaFrame's cursor_color, for a cursor that is not a filled block.
// UPAA_CELL_STRIKETHROUGH (through the text) and UPAA_CELL_OVERLINE (above it) are drawn in the foreground color.
// UPAA_CELL_FAINT draws the glyph and the lines at half strength.
// UPAA_CELL_BLINK marks text that blinks (not used for drawing: the core hides it while it is off).
// UPAA_CELL_CONVERTING marks text an input method converts, whose underlines are thicker.
// UPAA_CELL_COLOR marks a glyph with its own colors, such as an emoji: its red, green, blue and alpha are side by side in
// the atlas, each glyph_width wide.
enum {
    UPAA_CELL_UNDERLINE = 1 << 0,
    UPAA_CELL_WIDE_TAIL = 1 << 1,
    UPAA_CELL_CURSOR_LEFT = 1 << 2,
    UPAA_CELL_CURSOR_TOP = 1 << 3,
    UPAA_CELL_CURSOR_RIGHT = 1 << 4,
    UPAA_CELL_CURSOR_BOTTOM = 1 << 5,
    UPAA_CELL_UNDERLINE_DOUBLE = 1 << 6,
    UPAA_CELL_UNDERLINE_CURLY = 1 << 7,
    UPAA_CELL_UNDERLINE_DOTTED = 1 << 8,
    UPAA_CELL_UNDERLINE_DASHED = 1 << 9,
    UPAA_CELL_STRIKETHROUGH = 1 << 10,
    UPAA_CELL_OVERLINE = 1 << 11,
    UPAA_CELL_FAINT = 1 << 12,
    UPAA_CELL_BLINK = 1 << 13,
    UPAA_CELL_CONVERTING = 1 << 14,
    UPAA_CELL_COLOR = 1 << 15,
};

typedef struct {
    uint32_t cell_count;
    uint16_t cols;
    uint16_t rows;
    uint8_t background[4];
    // Incremented every time the atlas image changes. If it differs from last time, the texture is updated.
    uint64_t atlas_generation;
    // The cell with the cursor, the left half when it is on a wide character. Meaningless when cursor_in_view is false.
    uint16_t cursor_col;
    uint16_t cursor_row;
    // The cell is in view, also while the program hides the cursor, as Claude Code does with it at its input.
    bool cursor_in_view;
    // The find bar's search has more of the scrollback to go through: draw again soon.
    bool searching;
    // Milliseconds until the screen should be drawn again: the mascot changes, blinking text goes on or off, or a
    // program has held the screen for as long as it may (synchronized output). 0 if nothing is waiting (the mascot rests).
    uint32_t next_ms;
    // The color of the cursor's edges (UPAA_CELL_CURSOR_*): the one the program set (OSC 12), or the default foreground.
    uint8_t cursor_color[4];
    // The rows there are to scroll through (the scrollback and the screen), the row at the top of the view, and the
    // rows in view, for the scroller.
    uint64_t scroll_total;
    uint64_t scroll_top;
    uint64_t scroll_visible;
} UpaaFrame;

typedef struct {
    // Glyphs come from this row of the atlas image on; the rows before stay as they are until it starts over.
    uint32_t open;
    // Nothing is drawn from this row on.
    uint32_t end;
} UpaaAtlasRows;

// A font and its glyph atlas, shared by the renderers of every pane that draws with it.
// font_name is the font, then its fallbacks, one per line; fallbacks that are not installed are skipped.
// font_size_px is the pixel count after multiplying by the scale factor (2 on Retina). NULL if the font cannot be found.
UpaaFont *upaa_font_new(const char *font_name, double font_size_px);
// Changes the font (names and size as for upaa_font_new) for every renderer drawing with it. Returns false, keeping
// the old font, if it cannot be found.
bool upaa_font_set(UpaaFont *font, const char *font_name, double font_size_px);
void upaa_font_free(UpaaFont *font);
UpaaMetrics upaa_font_metrics(UpaaFont *font);
// Atlas image. 1 byte per pixel; each side is upaa_font_atlas_size pixels.
const uint8_t *upaa_font_atlas_pixels(UpaaFont *font);
UpaaAtlasRows upaa_font_atlas_rows(UpaaFont *font);
uint32_t upaa_font_atlas_size(void);
// How many times the atlas has started over (a new font, or no room left), which gives glyphs new places in it.
uint64_t upaa_font_atlas_clears(UpaaFont *font);

// font must outlive the renderer. It starts without the mascot (upaa_renderer_set_mascot). NULL on failure.
UpaaRenderer *upaa_renderer_new(UpaaFont *font);
void upaa_renderer_free(UpaaRenderer *renderer);
// Draws with another font from the next frame on, as when the pane moves to a screen of another scale. font must
// outlive the renderer.
void upaa_renderer_set_font(UpaaRenderer *renderer, UpaaFont *font);
// Whether typing goes to the pane (it starts so). Where it does not, the cursor is a hollow box.
void upaa_renderer_set_focused(UpaaRenderer *renderer, bool focused);
// Turns the mascot on (with its greeting) or off. The axolotl is drawn faintly behind the text, in cells nothing else
// uses.
void upaa_renderer_set_mascot(UpaaRenderer *renderer, bool on);
// Something happened in the pane (output, a key, a click), so the mascot's idle loop goes on for a while longer.
// After a while with nothing, it rests and next_ms no longer counts it.
void upaa_renderer_wake_mascot(UpaaRenderer *renderer);
// The mascot says words (UTF-8, len bytes) in a bubble beside it for a while, opening its mouth. Nothing when the pane
// does not draw it.
void upaa_renderer_say_mascot(UpaaRenderer *renderer, const char *words, size_t len);
// Plays the mascot's greeting again if the cell (col, row) is on it. Returns whether it was.
bool upaa_renderer_poke_mascot(UpaaRenderer *renderer, int32_t col, int32_t row);
// The text being composed with an input method.
typedef struct {
    // UTF-8. NULL if nothing is composed.
    const uint8_t *text;
    size_t len;
    // The clause being converted, in bytes of text. With a length of 0 none is, and it starts at the insertion point.
    size_t selected_start;
    size_t selected_len;
} UpaaPreedit;
// Writes the session's current screen into cells. cells may point directly at the contents of the Metal buffer.
// preedit is overlaid from the cursor's cell on, and on into the next rows, which moves the screen up where there are none.
UpaaFrame upaa_renderer_frame(UpaaRenderer *renderer, UpaaSession *session, const UpaaPreedit *preedit, UpaaCell *cells, size_t cap);
// Where the parts of a screen's text are: in UTF-16 units from its start.
typedef struct {
    uint32_t len;
    uint16_t cols;
    // The rows up to the last with text, the cursor or a selected cell. Those below it are not in the text.
    uint16_t rows;
    // Where the cursor's cell is, also while the program hides the cursor. Meaningless when has_cursor is false.
    uint32_t cursor;
    // The selected cells in view, with their ends the same when none are.
    uint32_t selected_start;
    uint32_t selected_end;
    // The cursor is in view.
    bool has_cursor;
} UpaaScreenText;
// Writes the text of the session's rows in view to out in UTF-16, at most cap units: a wrapped line as one, without the
// spaces that end a line but for those before the cursor, and hidden text (SGR 8) as spaces. starts has room for cells
// cells, and gets where the character of each begins, row by row, both halves of a wide one the same. A character that
// does not fit in out is left out, and so is a row that does not fit in starts.
UpaaScreenText upaa_renderer_screen_text(UpaaRenderer *renderer, UpaaSession *session, uint16_t *out, size_t cap, uint32_t *starts, size_t cells);
// The cell of the character at the byte at of preedit's text, or the one after its last, composed over the last frame's
// screen. Returns false while the cursor is not in view.
bool upaa_renderer_preedit_cell(const UpaaRenderer *renderer, const UpaaPreedit *preedit, size_t at, uint16_t *col, uint16_t *row);


#endif
