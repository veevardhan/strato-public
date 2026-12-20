# Strato installer

Installs Strato on a new Ubuntu machine (24.04 or newer, x86_64), on any provider:

```bash
curl -fsSL https://raw.githubusercontent.com/veevardhan/strato-public/main/install.sh | sudo bash
```

You need the **install key** you were given (`SIK-…`). It works once, on one server. Before you start:

- point your domain's DNS A record at this machine (the domain you were onboarded with);
- allow ports 80 and 443 in your provider's firewall;
- know how to open your provider's web console: the installer closes SSH to the internet when it finishes.

The installer activates the key, then sets up Docker, Strato, HTTPS, nightly backups and automatic updates. It offers
to sign this server in to Tailscale (optional; the way in by SSH once SSH is closed). It ends with a one-time setup
link: open it to choose Strato's password, add a passkey and save your recovery codes.

Updates install only while the server's deploy lock is off (Settings > Server), and the lock switches itself off over
the weekend.

This repository holds only this small starter. It contains no key and no Strato code: Strato's real installer comes
from its private image once your install key is accepted.
