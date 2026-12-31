# 📦 Fshare

> Send and receive files between devices over the internet. Run it on **one side**; the other side only needs `curl`.

![Shell](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnubash&logoColor=white)
![Python](https://img.shields.io/badge/python-3.7%2B-3776AB?logo=python&logoColor=white)
![Developer](https://img.shields.io/badge/developer-IMApurbo-orange)

## ✨ Features

- ⬆️⬇️ Upload and download through one URL
- 🌍 Public link via [Cloudflare quick tunnels](https://github.com/cloudflare/cloudflared), no port forwarding
- 🏠 LAN-only mode
- 🎬 Animated upload and download progress
- ⏯️ Resumable downloads
- 🔑 Random secret token in every URL
- 🛡️ Uploads never overwrite existing files

## 📋 Requirements

Only on the device running the script: `bash`, `python3`, and `cloudflared` (not needed for LAN mode).

## 🚀 Installation

```bash
git clone https://github.com/IMApurbo/Fshare.git
cd Fshare
chmod +x fshare.sh
```

## 🛠️ Usage

```bash
./fshare.sh [-l] [folder] [port]
```

| Command | What it does |
|---|---|
| `./fshare.sh` | Share `./shared` over the internet |
| `./fshare.sh ~/files` | Share another folder |
| `./fshare.sh -l` | LAN only |
| `./fshare.sh ~/files 9000` | Use a custom port |

On the other device (needs `bash` and `curl`), replace `URL` with the printed one:

```bash
source <(curl -fsS URL/@fs)
fls                 # list files
fsend file.zip      # upload a file or folder
fget file.zip       # download (resumable)
```

Plain curl also works: `curl -# -O URL/file.zip` and `curl -# -T file.zip URL/`.

## ⚠️ Limits

Cloudflare rejects uploads over about 100 MB per request; split larger files with `split -b 90M`. Each run gets a new URL. Quick tunnels are meant for temporary use.

## 🔒 Security

- Anyone with the full URL can read and upload files in the shared folder. Share it privately.
- Traffic passes through Cloudflare, so encrypt sensitive files first.
- Never share your home folder. Press `Ctrl+C` when done.

## 👨‍💻 Developer

Made by **IMApurbo**
