// TEMPORARY. Logs like macOS's Japanese input when its text is lost: a text, hundreds of lines of assets, an exception with
// its calls, more assets. In a library named InputMethodKit, whose name the log shows.
#import <Foundation/Foundation.h>
#import <os/log.h>
static void deep(int n) { if (n == 0) { id nothing = nil; (void)[NSDictionary dictionaryWithObject:nothing forKey:@"made-up"]; } else { deep(n - 1); NSLog(@"never"); } }
void say(void) {
  os_log_t kit = os_log_create("", ""), assets = os_log_create("com.apple.MobileAsset", "AutoSet");
  os_log(OS_LOG_DEFAULT, "Setting marked text");
  for (int i = 0; i < 400; i++) { os_log(assets, "MA-auto-set lock %d\n{\n    \"lock of com.apple.linguisticdata\" = 1;\n}", i); usleep(500); }
  @try { deep(40); } @catch (NSException *e) {
    os_log(OS_LOG_DEFAULT, "exception in IMKServer:\n\t%{public}@\n\t%@\n\t%@\n%@", e.name, e.reason, e.userInfo, e.callStackSymbols);
    printf("exception: %lu characters of calls, %lu calls\n", e.callStackSymbols.description.length, e.callStackSymbols.count);
  }
  for (int i = 0; i < 400; i++) { os_log(assets, "MA-auto-set lock %d\n{\n    \"lock of com.apple.linguisticdata\" = 1;\n}", i); usleep(500); }
  os_log(OS_LOG_DEFAULT, "Deactivate Server");
  (void)kit;
}
