# iitj_auto_login

Auto-login for the IITJ campus internet (FortiGate captive portal at `gateway.iitj.ac.in:1003`).

Runs every minute via a systemd user timer. When the portal session expires it logs you back in automatically.

## Install (one-liner)

```bash
curl -sSL https://raw.githubusercontent.com/sudhirpratapyadav/iitj_auto_login/main/install.sh | bash
```

You'll be prompted for your IITJ username and password. Files go into `~/iitj_auto_login/`.

To survive logouts on a server you're not always SSH'd into, also run:

```bash
sudo loginctl enable-linger $USER
```

## Install (manual)

```bash
git clone https://github.com/sudhirpratapyadav/iitj_auto_login.git
cd iitj_auto_login
bash install.sh
```

## Requirements

- Linux with `systemd` (Ubuntu, Debian, Arch, Fedora — anything modern)
- `curl`, `python3` (both ship with most distros)
- A user account on the machine (no root needed for the install itself)

## How it works

Every minute the script:
1. Probes `http://detectportal.firefox.com/success.txt`. If the body is `success`, it does nothing.
2. Otherwise, fetches a fresh "magic" token from the FortiGate redirect.
3. POSTs your credentials to `https://gateway.iitj.ac.in:1003/` with `--http1.1` (FortiGate breaks on HTTP/2).
4. Re-probes to confirm internet works, then exits.

State transitions (`offline -> online`) and failures are logged. Steady state produces no log spam.

## Useful commands

| What | Command |
|---|---|
| Live log    | `tail -f ~/iitj_auto_login/logs/iitj_login.log` |
| Force a run | `systemctl --user start iitj-login.service` |
| Timer status | `systemctl --user status iitj-login.timer` |
| Disable temporarily | `systemctl --user stop iitj-login.timer` |
| Re-enable | `systemctl --user start iitj-login.timer` |
| Change password | edit `~/iitj_auto_login/.credentials.json` (no restart needed) |

## Uninstall

```bash
bash ~/iitj_auto_login/uninstall.sh
```

## Security notes

- Your password is stored in `~/iitj_auto_login/.credentials.json` with `chmod 600` (only your user can read it).
- This is the same security model as `~/.netrc`, `~/.ssh/`, or any other dotfile that holds credentials. Anyone with root on the machine can read it.
- The script uses `curl -k` because the FortiGate's certificate chain is incomplete on some systems. Connections are still TLS-encrypted; only chain verification is skipped.

## Troubleshooting

**"LOGIN FAILED"** in logs — check the password in `.credentials.json`. The portal message is logged after `portal_msg:` for clues.

**"no magic token in redirect response"** — you're probably already online, or the gateway is unreachable. The script handles the "already online" race automatically.

**Timer not firing** — check `systemctl --user list-timers iitj-login.timer`. If the user systemd instance isn't running (common right after first boot), `loginctl enable-linger $USER` fixes it permanently.

## License

MIT
