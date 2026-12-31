# 📦 Fshare

> Send and receive files between devices over the internet. Run it on **one side**; the other side only needs `curl`.

![Shell](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnubash&logoColor=white)
![Python](https://img.shields.io/badge/python-3.7%2B-3776AB?logo=python&logoColor=white)
![Developer](https://img.shields.io/badge/developer-IMApurbo-orange)

## ✨ Features

- ⬆️⬇️ Upload and download through one URL
- 🌍 Public link via [serveo.net](https://serveo.net), no port forwarding
- 🏠 LAN-only mode
- ⏯️ Resumable downloads
- 🔑 Random secret token in every URL
- 🛡️ Uploads never overwrite existing files

## 📋 Requirements

Only on the device running the script: `bash`, `python3`, and `ssh` (not needed for LAN mode).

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

On the other device, replace `URL` with the printed one:

```bash
curl URL/                                  # list files
curl -f -C - -O URL/file.zip               # download (resumable)
curl -T file.zip URL/                      # upload
tar czf - myfolder | curl -T - URL/myfolder.tar.gz   # send a folder
```

## ⏱️ Serveo time limit

Anonymous tunnels expire after 10 minutes. To keep them open, create a free account at serveo.net and add your SSH public key (`ssh-keygen -t ed25519` creates one).

## 🔒 Security

- Anyone with the full URL can read and upload files in the shared folder. Share it privately.
- Traffic passes through serveo.net, so encrypt sensitive files first.
- Never share your home folder. Press `Ctrl+C` when done.

## 👨‍💻 Developer

Made by **IMApurbo**
