# Strato installer

Installs Strato on a new Ubuntu machine (24.04 or newer, x86_64), on any provider:

```bash
curl -fsSL https://raw.githubusercontent.com/veevardhan/strato-public/main/install.sh | sudo bash
```

You need the **Strato key** you were given. The installer asks for it, then for your domain and a short name for this
server. Before you start:

- point your domain's DNS A record at this machine;
- allow ports 80 and 443 in your provider's firewall.

The installer sets up Docker, Strato, HTTPS, nightly backups and automatic updates. Updates install only while the
server's deploy lock is off (Settings > Server), and the lock switches itself off over the weekend.

This repository holds only this small starter. It contains no key and no Strato code: the key downloads Strato's real
installer from its private package. You can replace the key later in Strato under Settings > Server > Strato key.
