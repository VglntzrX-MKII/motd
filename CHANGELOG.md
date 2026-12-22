# Changelog

The original "Land of Linux" script is 1.0-alpha. The versions after it were all done in one go,
so the split into 2.0 / 2.1 / 2.2 is just a way to group the changes.

## 2.6.0

- New CPU usage line above Load: how busy the CPUs are right now, with a meter. It's measured over 0.1 s
  at login (two readings of `/proc/stat`), which makes a login about 0.1 s slower.
- The numbers are coloured like their meters, not just the meters: Memory, Swap, CPU and each
  Disk percentage, green below 75%, yellow from 75%, red from 90%. Each load average is coloured
  by load per CPU core on the same scale.
- Swap shows its percentage and a meter, like Memory.

## 2.5.0

- `install.sh`: install with one `curl ... | sudo sh` line, and remove with `--uninstall`. It picks the
  apt or dnf hook by itself and fills the cache once. `MOTD_REF` pins a branch, tag or commit. The
  banner script itself is unchanged from 2.4.1.

## 2.4.1

- The security count on Ubuntu counted packages that only have "security" in their name, like
  `php-symfony-security-core` from noble-updates. It now looks only at the repo the update comes from.
- On Fedora 36+ (and EL10) `/var/lib/rpm` is a symlink, which the freshness check didn't follow, so
  the cache didn't go out of date after `dnf upgrade`. dnf5's cache folder is watched too.
- Without apt or dnf (Arch, openSUSE) Reboot said `not needed` without checking anything. It now
  says `unknown`.
- The Ctrl-C trap around the banner is gone. The subshell has its own, and the old one cleared any
  Ctrl-C trap an earlier login script had set.
- The CPU line on arm64 was empty with a non-English locale (lscpu translates its labels).

## 2.4.0

- Works in more shells. The function body now runs in a subshell, so nothing it sets can end up in
  your shell, whatever the shell. Before, ksh93 (no `local`) printed three errors and was left with
  about 50 of the script's variables. zsh on Ubuntu needs one line in `/etc/zsh/zprofile`, see the
  README.
- Long values wrap. A failed login with a long username from an IPv6 address made the Failures line
  over 100 columns, so root lost the box on an 80-column terminal. Values over 65 characters now
  continue on the next line, colour and all.
- Failed-login usernames are cut to 12 characters and non-ASCII letters show as `?`.
- The rotated `wtmp.1` / `btmp.1` is read too when it was last written in the past 24 hours (so it
  can still hold records from that window). The login and failure counts no longer reset on the day
  the logs rotate.
- `TERM=dumb` gets no colour codes, same as `NO_COLOR`.
- Failed logins: a username can't pass itself off as the source IP or time any more. sshd stores
  whatever username the client sends, spaces included, so one like `a 1.2.3.4 2026-12-19T00:00:00`
  used to show up as coming from 1.2.3.4. The fields are now read from the right.
- Ctrl-C in ksh93 said `check failed` and still ran the next dnf call, because ksh93 reports a
  child killed by Ctrl-C as 258 instead of 130.

## 2.3.1

- On Ubuntu, `apt update` didn't make the cache count as out of date. apt gives downloaded package
  lists the mirror's publish date, so they always looked older than the cache. Without the apt hook,
  a node could keep showing "up to date" after new security updates arrived. The check now also
  looks at the lists folder, which does get the download time.
- `check failed (no local apt/dnf metadata)` is now just `check failed (no local metadata)`.
- The Reboot line no longer takes leapp's leftover `vmlinuz-upgrade` in `/boot` for a newer kernel
  (it showed `required (boots upgrade)`).

## 2.3.0

- Update cache. The result of the apt/dnf check is saved in `/var/cache/motd/updates` and logins
  read it instead of running apt or dnf. A normal login on Alma 8 went from 2 to 4 seconds to about
  0.3 s.
- Only root writes the file: a hook after `apt update` and every dpkg run (Ubuntu), a drop-in on
  `dnf-makecache.service` (Alma), and any root login. Everyone else, sudo or not, only reads it.
  The hook files are in `contrib/`. The hook runs the same script with `MOTD_REFRESH=1`, which skips
  the login guards, prints nothing and only saves, so there's no second copy of the check logic.
- A login ignores the file and runs the live check when it isn't root-owned, is writable by others,
  was written before the last boot, is older than any apt/dpkg/dnf/rpm data, or doesn't parse.
  Partial results (a timed out security check, an unknown restart state) are never saved.
- The file is written to a temp file and renamed, so readers never see half a file, and it is
  replaced in place, so it can't pile up and needs no log rotation. Stale temp files from a killed
  run are cleaned up.
- Without the hooks nothing breaks. A root login still fills the cache, and everything else runs
  live like 2.2.0.
- Checked on Ubuntu 16.04 and 24.04 with the real apt hook, and on Alma 8 and 9 with real dnf.

## 2.2.0

Fixes from running it on real nodes and from audits.

- Root didn't get the box. sshd pads its process name in `w` with hundreds of spaces and only root
  can see that process, which made the longest line wider than any terminal. Trailing spaces are
  now trimmed before the width is measured.
- Root also missed the box on an 80 column terminal because two lines were too long. The Reboot
  line is shorter now (`required (boots <version>)`) and Failures is split over two lines.
- "Your last login" could point at the wrong session. It skipped every earlier login that used the
  same pts name, and those get reused constantly. It now skips only the session you're in.
- Normal users on Alma got `check timed out` when a repo had `repo_gpgcheck=1` (Grafana, in our
  case). dnf tried to fetch the repo key and asked to import it, on the keyboard, during login. The
  dnf calls now pass `--setopt='*.repo_gpgcheck=0'`, and apt and dnf run with stdin from `/dev/null`.
- Reboot said "required" on every login when the `needs-restarting` plugin wasn't installed. dnf
  exits 1 for "no such command", same as for "reboot needed". It now also needs real output.
- Reboot said "not needed" when it hadn't actually checked (non-root can't run `grubby`, or dnf
  timed out). It shows `unknown (restart check did not run)` now, and non-root users fall back to
  the newest kernel in `/boot`.
- Nothing is printed inside tmux or screen anymore.
- Removed the `checking for updates...` message.

## 2.1.0

- Everything is in one rounded box (btop style) with `user@host` as the title and `Disk` and
  `Sessions` dividers. The colour strip at the bottom is gone.
- The box colour follows the distro, taken from `os-release` (`ID`, then `ID_LIKE` so derivatives
  get their parent's colour). The title, headings and labels use the same colour. Unknown distros
  get cyan.
- If the box doesn't fit the terminal, or the width is unknown, a plain layout is printed so no
  `df` or `w` line is ever cut. The width comes from `stty size` because `$COLUMNS` isn't set yet
  at login.
- Non-UTF-8 locales get an ASCII box.

## 2.0.0

Rewrite. Everything the old script showed is still there, plus the things admins check by hand
after logging in. All of it is read live.

- Updates: pending count, security count, new kernel. Local metadata only, 10 second cap per call.
  Failures are reported as `check failed`, `check timed out` or `check skipped (Ctrl-C)` instead of
  a false "up to date".
- Reboot: running kernel against the default boot kernel, Ubuntu's reboot flag with package names,
  and `dnf needs-restarting -r`.
- Logins in the last 24 hours and your previous login. Failed logins (count, latest, top IP) when
  `/var/log/btmp` is readable. Odd usernames in that log (empty, spaces, control characters) are
  handled. Failed systemd units.
- fastfetch-style system lines: OS, kernel, uptime, CPU, load, memory with a bar, swap, IP, date.
  The hostname moved into the box title.
- Disks: every filesystem `df -h` lists, with a bar. Mount points with spaces work. A hung NFS
  mount costs half a second, then local filesystems are shown with a warning.
- Sessions: the full `w` output.
- Prints only for interactive logins on a terminal. Plain POSIX shell so bash and dash can both
  source it. No `exit`, no leftover variables or functions. Ctrl-C skips just the update check.
  `NO_COLOR` turns colour off.
- Output goes through `printf '%s'` and awk instead of `echo -e`, so escape sequences in mount
  points and the like aren't interpreted.
- Dropped: the greeting, the star line, the colour variables, the commented-out code, uptime
  seconds, and the `Avail` column and header line from `df`.

## 1.0-alpha

The original script.

- Greeting ("Welcome <user> to the Land of Linux"), date, hostname, CPU model, `df -Ph`, `w`,
  uptime down to the second, and a red line of stars.
- Printed in every login shell, including `bash -lc` and `su -c`, and even when output wasn't a
  terminal.
- Used `echo -e` (dash prints that `-e` literally) and left around 20 variables behind in the
  user's shell.
- `df` had no timeout, so a dead NFS mount could hang the login.
- No update, reboot or login info.
