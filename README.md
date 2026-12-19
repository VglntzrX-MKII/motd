# motd.sh

Login banner for our Linux nodes. It prints one box with the basics (OS, load, memory), what
updates are waiting, whether a reboot is due, recent logins and failed logins, disk usage and
who else is logged in. It replaces the old "Land of Linux" script.

Nothing is fetched from the network. The update check is kept in one small cache file that root
keeps fresh, and if that file is missing or out of date the check just runs at login instead.

```
╭─ root@web01 ─────────────────────────────────────────────────────────────────────────╮
│ OS         AlmaLinux 8.10 (Cerulean Leopard) x86_64                                  │
│ Kernel     4.18.0-553.200.2.el8_10.x86_64                                            │
│ Uptime     12d 3h 41m                                                                │
│ CPU        Intel(R) Xeon(R) Gold 6278C CPU @ 2.60GHz (4)                             │
│ Load       0.15 0.48 0.28                                                            │
│ Memory     1.2G / 7.5G (16%)  ■■········                                             │
│ Swap       none                                                                      │
│ IP         192.0.2.10                                                                │
│ Date       Sat 19 Dec 2026 16:55 CST                                                 │
│                                                                                      │
│ Updates    27 pending, 3 security                                                    │
│ New kernel 4.18.0-553.211.1.el8_10 available                                         │
│ Reboot     required (boots 4.18.0-553.211.1.el8_10)                                  │
│ Logins     6 in 24h, your last 4m ago from 198.51.100.7                              │
│ Failures   113 in 24h, last 2m ago admin@203.0.113.9                                 │
│            top 203.0.113.9 x40                                                       │
├─ Disk ───────────────────────────────────────────────────────────────────────────────┤
│  /dev/vda1  /                 17G / 40G    ■■■■■·····  45%                           │
├─ Sessions ───────────────────────────────────────────────────────────────────────────┤
│   16:56:03 up 5 min,  1 user,  load average: 0.13, 0.47, 0.27                        │
│  USER     TTY      FROM             LOGIN@   IDLE   JCPU   PCPU WHAT                 │
│  alice    pts/0    198.51.100.7     16:55    0.00s  0.04s  0.01s w                    │
╰──────────────────────────────────────────────────────────────────────────────────────╯
```

The values above are made up. The box takes its colour from the distro: orange on Ubuntu,
magenta-red on Debian, blue on Fedora, sky blue on AlmaLinux, and so on. Anything unknown is cyan.

## What the lines mean

- **Updates / New kernel**: how many packages could be upgraded, how many of those are security
  fixes, and whether a newer kernel is among them.
- **Reboot**: `required` if the default boot kernel is newer than the running one, if Ubuntu has
  flagged a reboot, or if `needs-restarting` says core libraries changed. `unknown` if the check
  couldn't run.
- **Logins**: logins in the last 24 hours and when and from where you last logged in.
- **Failures**: failed logins in the last 24 hours, the latest attempt and the most active source
  IP. Only root (or the `utmp` group) can read `/var/log/btmp`, so other users don't get this line.
- **Failed**: systemd units that are in a failed state. Only shown when there are any.
- **Disk**: everything `df -h` lists, with a usage bar (yellow from 75%, red from 90%).
- **Sessions**: the full output of `w`.

## Where it works

Tested on AlmaLinux 8, AlmaLinux 9 and Ubuntu 24.04. It should be fine on other RHEL and Debian
family systems. It's plain POSIX shell and also works when dash sources it (`sh -l` on Ubuntu).

Shells: bash, dash, zsh, ksh93 and mksh all show it, as long as their login setup reads
`/etc/profile.d`. bash, dash and the ksh family do that through `/etc/profile`, and so does zsh on
Alma. zsh on Ubuntu and Debian doesn't, so add this line to `/etc/zsh/zprofile` there:

```
emulate sh -c '. /etc/profile.d/motd.sh'
```

fish doesn't read `/etc/profile.d` at all and isn't supported.

Distros without apt or dnf (Arch, openSUSE) get the banner without an Updates line, and Reboot
says `unknown`. Fedora with dnf5 should work (the options the script uses exist there), but it
hasn't been tested against real dnf5 output.

## Installing

As root, from this directory. First the banner itself:

```bash
install -m 0644 motd.sh /etc/profile.d/motd.sh
```

If the node already has the old script there, this replaces it. That alone is enough to get a
working banner, but every login runs the update check itself (2 to 4 s on Alma 8). To make logins
fast, also install the small hook that refreshes the cache, for your distro.

Ubuntu / Debian:

```bash
install -m 0644 contrib/apt-motd-refresh.conf /etc/apt/apt.conf.d/99motd-refresh
```

AlmaLinux / RHEL family:

```bash
install -D -m 0644 contrib/dnf-makecache-motd.conf /etc/systemd/system/dnf-makecache.service.d/motd.conf
systemctl daemon-reload
```

Then fill the cache once, so the first login isn't the slow one:

```bash
MOTD_REFRESH=1; . /etc/profile.d/motd.sh
```

(or just log in as root once; a root login saves the result too).

To remove everything: delete `/etc/profile.d/motd.sh`, the hook file you installed (and run
`systemctl daemon-reload` on Alma), and `/var/cache/motd`.

If you also have a static `/etc/motd` or sshd's `PrintMotd` turned on, those print on their own and
you'll see both.

## How it behaves

It only prints for interactive logins on a terminal. scp, sftp, rsync, ansible and anything else
non-interactive get nothing, and neither do `su` without `-` and `sudo -s`. It also stays quiet
inside tmux and screen, since every pane there is a login shell.

The update numbers come from the package metadata already on disk, the same data `apt` and `dnf`
use. On Ubuntu that's `apt-get -s dist-upgrade` (a dry run). On EL it's `dnf -C repoquery`, plus
`needs-restarting -r`. The distro's own timers keep that metadata fresh, so the numbers are as
current as the last refresh. The script never runs `apt update` or `dnf makecache` itself.

Working that out is the slow part, so the result is kept in `/var/cache/motd/updates` (one line,
root-owned, readable by everyone). Only root writes it: the hook from the install step runs right
after `apt update` / every dpkg run on Ubuntu, and right after dnf's own makecache timer on Alma.
A root login saves it too. Everyone else, with or without sudo, only reads it. A login uses the file
only if all of these hold, otherwise it runs the live check as before:

- root owns the file and nobody else can write it
- it was written since the last boot (the "core libraries updated" state means nothing after a reboot)
- no apt, dpkg, dnf or rpm data is newer than the file
- the content looks right (version tag, numbers)

The file is one line of six space-separated fields. You can read it with
`cat /var/cache/motd/updates`:

```
v1 16e6fc5a-ad9f-4017-b79d-cb4e8046f79b 27 3 4.18.0-553.211.1.el8_10 1
```

| Field | Example | Meaning |
|---|---|---|
| 1 | `v1` | Format version. A login ignores the file if this isn't `v1`. |
| 2 | `16e6fc5a-...` | ID of the boot it was written in (`/proc/sys/kernel/random/boot_id`). It changes on every reboot, so a login ignores the file after a reboot. |
| 3 | `27` | Pending updates (upgradable packages). `0` shows "up to date". |
| 4 | `3` | How many of those are security updates. |
| 5 | `4.18.0-553.211.1.el8_10` | Newest kernel among the updates, or `-` for none. |
| 6 | `1` | `1` if core libraries changed since boot (dnf `needs-restarting` said reboot, "core libraries updated"), `0` if not. |

So `v1 <boot id> 0 0 - 0` means nothing to upgrade, no new kernel, no restart pending. The kernel the
bootloader will boot isn't in this file, since that check is quick and runs at every login.

It's the same trick Ubuntu's own update-notifier uses, with a check on the way in so the banner
never shows numbers older than the package data. The file is replaced in place (written to a temp
file, then renamed), so it never grows and there's nothing to rotate. It lives in `/var/cache`
because that's where regenerable data goes; `/var/log` is for logs.

A login shouldn't hang because of it:

- Each apt/dnf call is cut off after 10 seconds and the line says `check timed out`.
- Ctrl-C skips the update check and the rest of your login scripts still run.
- apt and dnf can't read the keyboard, so they can't sit on a prompt.
- `df` gets half a second. If a network mount is hanging, you get the local filesystems and a warning.

Long values (IPv6 addresses, a node with lots of IPs, a pile of failed units) wrap onto the next
line under the value column, so the box still fits an 80-column terminal. Usernames from failed
logins are picked by whoever is attacking, so they're cut to 12 characters (with a `+` at the end)
and anything that isn't plain ASCII shows as `?`.

If the box is wider than your terminal, or the width can't be found, you get a plain layout instead
so nothing is cut off. Non-UTF-8 sessions get an ASCII box. `NO_COLOR=1` or `TERM=dumb` turns colour off.
Nothing is left behind in your shell afterwards. The only file it ever writes is the root-owned cache above.

### How long it takes

With a valid cache a login takes a fraction of a second everywhere (about 0.3 s on Alma 8 in our
test, down from 2 to 4 s). Without one it runs the live check: Ubuntu about 0.1 s, AlmaLinux 9 about
1 s, AlmaLinux 8 2 to 4 s (dnf starting up three times, more with lots of repos or slow plugins).
After someone runs `apt` or `dnf` the cache is out of date until the next refresh, and logins in
between use the live check.

## Things to know

- **Reboot line for normal users.** `grubby` needs root to read the boot config. For everyone else
  the newest kernel in `/boot` is used instead, so if someone pinned an older default kernel, normal
  users will see "required" while root sees the right answer.
- **dnf skips the repo signature check here.** The calls use `--setopt='*.repo_gpgcheck=0'`. The
  signature keys are stored per user, so without this a normal user's dnf tries to download a repo
  key and asks to import it (we hit this with the Grafana repo). Root's dnf already verified the
  metadata when it downloaded it, and users can't write to that cache. The script only reads it.
- **Missing `needs-restarting`.** If `dnf-plugins-core` isn't installed, the Reboot line says `unknown`.
- **Stale numbers.** If the refresh timers are off, the update counts go out of date. `check failed`
  means there's no metadata at all.
- **After `dnf upgrade` on Alma** the cache is out of date until the next `dnf-makecache.timer` run
  (usually within the hour) or a root login. Until then logins run the live check. On Ubuntu the
  dpkg hook refreshes it right away.
- **Clock jumps.** The freshness check compares file times. Package data dated in the future (a
  mirror with a wrong clock, say) makes the cache look out of date every time, so you get the live
  check instead. Slower, never wrong.
- **The Alma hook is untested on real systemd.** The command it runs is tested on Alma 8 and 9, but
  the drop-in itself needs one look on a real node: `systemctl start dnf-makecache.service` and
  check that `/var/cache/motd/updates` changed.
- **Ubuntu 24.04 and `w`.** `w` there asks logind for sessions, so the TTY column can be empty and
  a session can show up twice. That's `w`, not this script. We print it as is.
- **Old SSH sessions.** `w` lists whatever sshd still thinks is open. If a client disappeared
  (laptop lid, crashed terminal) it stays listed for hours. Setting `ClientAliveInterval 300` and
  `ClientAliveCountMax 2` in sshd's config drops those after about ten minutes.
- **`w` output isn't cleaned.** Process titles from other users' sessions are shown as they are.
- **Log rotation.** wtmp and btmp are rotated monthly. If the rotated `wtmp.1` / `btmp.1` was last
  written in the past 24 hours, it can still hold records from that window, so it's read as well and
  the counts don't drop to zero on the 1st. Older compressed archives aren't read.
- **Box characters look wrong.** The box is drawn with UTF-8 characters when the session says it's
  UTF-8 (`LANG`). A terminal that isn't set to UTF-8 but gets such a `LANG` from the server shows
  junk. Fix the terminal's character set, or set `LANG=C` to get the ASCII box.

## Tests

`test_motd.sh` runs the banner as an interactive login shell on a fake terminal, with stand-ins
for `apt-get`, `dnf`, `grubby`, `last`, `lastb`, `systemctl` and `w`. It covers the output lines,
when the banner stays silent, the box layout (with and without colour, narrow terminals, ASCII),
Ctrl-C, a stuck dnf, a missing plugin, and leaks into the shell. It also covers the cache: what the
refresh writes (and doesn't), reading it as a normal user, and every reason a login has to ignore it
(another boot, newer package data, wrong owner, writable by others, garbage), long values at 80
columns, log rotation, and zsh, ksh93 and mksh when they're installed. 90 checks on Ubuntu 24.04, 12 more with
those shells. A few skip themselves where they can't run: the normal-user checks need `setpriv`
(not on Ubuntu 16.04), and the rpm symlink check needs a system without `/var/lib/rpm`. The test
copies `motd.sh` and points it at a test folder, because the real path is fixed in the script.

Run it as root in a throwaway container. It creates `/var/log/btmp`, an apt list file, a fake
`/boot/vmlinuz-99.1.0-test` and a fake `/boot/vmlinuz-upgrade.x86_64`, then removes them. If either
of the `/boot` files already exists (leapp-upgraded nodes have the second one), it refuses to run:

```bash
docker run --rm -v "$PWD":/t:ro almalinux:8  sh /t/test_motd.sh
docker run --rm -v "$PWD":/t:ro almalinux:9  sh /t/test_motd.sh
docker run --rm -v "$PWD":/t:ro ubuntu:24.04 sh /t/test_motd.sh
```

It ends with `all passed` when everything is fine.
