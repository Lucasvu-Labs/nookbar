# NookBar: root-cause-debugging

- Evidence NookBar leaves: the build log (`agk run verify -- 'make build'` names it); the unified log (`make logs-recent LAST=10m`, subsystem `com.lucasvu-labs.nookbar`, categories `app` and `scanner`); crash reports `~/Library/Logs/DiagnosticReports/NookBar-*.ips` and `NookBarScanner-*.ips` (a Swift 6 run-time isolation failure names the actor and the call); `make sign-check` and `make bundle-tree` for signing and embedding; `make smoke` for launch, single copy, XPC, restart and quit; `make snapshots` for what a window or menu shows, in English and Vietnamese; `git log -p` and `git diff` on the failing code.
- Find the first boundary where the data goes wrong: the system call in the adapter, the port, the model, the view.
- Never investigate by resetting permissions (`tccutil`), killing system or other apps' processes (`killall`, `pkill`), clearing NookBar's defaults or data, or adding code that logs personal data. UI steps are the owner's: ask for the exact steps and what they saw. A command a guard denies goes to the owner in a fenced `bash` block.
- A bug that depends on the macOS version says which versions were checked (26, 27).
- Regression tests use fakes and a defaults suite of their own, and fail on the old code because of the bug. Report in Vietnamese.
