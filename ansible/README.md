# Ansible - provision laptop :computer:

This repo aims at provisionning my personal laptop (debian base with XFCE). It 
actively uses my personal [dotfiles](https://github.com/lbesnard/dotfiles).

It will install:
* i3 windows manager and i3blocks
* Shell tools
  * zsh (via [zplug](https://github.com/zplug/zplug)) powerful bash alternative
  * tmux (via [tpm](https://github.com/tmux-plugins/tpm)) (key binding ctrl-a in host and ctrl-b in guest vi ssh)
  * [fzf](https://github.com/junegunn/fzf) (perform vi ** tab for example)
  * [autojump](https://github.com/wting/autojump) j (z is disabled)
  * [ranger](https://ranger.github.io/) (terminal file manager)
  * find (fd, ag, [ripgrep](https://github.com/BurntSushi/ripgrep))
* [vim-plug](https://github.com/junegunn/vim-plug)
* [neovim](https://github.com/neovim/neovim/) (vim replacement) with its python3 conda environment
* git tools
  * [tig](https://github.com/jonas/tig)
  * [forgit](https://github.com/wfxr/forgit) (```glo```, ```gla```, ```gd```)
* [lnav](https://github.com/tstack/lnav) (log viewer)
* [linuxbrew](https://docs.brew.sh/Homebrew-on-Linux)
* [cheat](https://github.com/chrisallenlane/cheat) (```cheat find```  for example)
* [pgcli](https://www.pgcli.com/) (psql client with fuzzy search)
* [colorls](https://github.com/athityakumar/colorls)
* [powerline fonts](https://github.com/powerline/fonts)
* [nerds-fonts](https://github.com/ryanoasis/nerd-fonts/blob/master/readme.md#font-installation)
* [dotbot](https://github.com/anishathalye/dotbot)
* anaconda3 python environment 

* Work related 
  * git repositories
  * conda environment for data-services
  * NetCDF libraries

Most packages are installed via the debian apt-get tools. However, many get also
installed via Homebrew/Linuxbrew. This way ensures to be able to install software 
and their latest version on various machines were sudo access is not granted

# Installation
## 1.1 install private key
install key (usually ```id_rsa```)to $HOME/.ssh (600)
```bash
chmod 600 ~/.ssh/config
chmod 644 ~/.ssh/id_rsa.pub
chmod 600 ~/.ssh/id_rsa
ssh-add
```
## 2. Running via ansible-pull 
### 2.1 Full System (Sudo Required)

This runs local.yml, which imports system.yml (for root/apt tasks) and user.yml.


```
ansible-pull -U https://github.com/lbesnard/Fleet-Control.git \
             -d ~/ansible_pull_tmp \
             -i ansible/hosts \
             ansible/local.yml -K

```

### 2.2 Without sudo (and if ansible priorly installed via linuxbrew)
```bash
ansible-pull -U https://github.com/lbesnard/Fleet-Control.git remote.yml -i hosts
```

### 2.3 Install specific tag with no sudo privileges
```bash

ansible-pull -i hosts user.yml -U https://github.com/lbesnard/Fleet-Control.git -t conda
ansible-pull -i hosts user.yml -U https://github.com/lbesnard/Fleet-Control.git -t neovim
```

### 2.4 Run locally (examples)
```bash
git clone https://github.com/lbesnard/Fleet-Control.git
cd Fleet-Control

# run as root
/usr/bin/ansible-playbook -i hosts local.yml -K

# run as non sudo user
ansible-playbook -i hosts remote.yml --skip-tags apt
#or
ansible-playbook -i hosts user.yml --skip-tags apt

# run as non sudo user with a specific tag
ansible-playbook -i hosts remote.yml -t conda
# or
ansible-playbook -i hosts user.yml -t conda
```

### 2.5 List Tags

```bash
ansible-playbook user.yml --list-tags
```

## 3 Post Installation
install manuall vbox ext pack because of manual licencing
```sudo apt-get install virtualbox-ext-pack```


# Proxmox provisionning 🧱

### Location-Based Execution
These playbooks use the encrypted `vars/vault.yml` / `vars/paths.yml`, so they need the vault password
(`--ask-vault-pass`, `--vault-password-file .vault_pass`, or `export ANSIBLE_VAULT_PASSWORD_FILE=.vault_pass`).
The local / `ansible-pull` playbooks (`local.yml`, `user.yml`, `remote.yml`) do not.

| Location | Command |
| :--- | :--- |
| **BrownFunk** | `ansible-playbook -i inventories/brownfunk.ini setup_homelabs.yml"` |
| **BeeFunk** | `ansible-playbook -i inventories/beefunk.ini setup_homelabs.yml"` |

### Role-Based Execution
* **NAS Servers:**
  ```bash
  ansible-playbook -i inventories/brownfunk.ini setup_homelabs.yml --limit "nas_servers"

# 📈 Scaling: Adding a New Project to Proxmox

To add a new environment (e.g., `bluefunk`), follow these three steps:


## 1. Update `vars/paths.yml`

Add the directory structure for the new project in the `storage_map`:

```yaml
bluefunk:
  shared: "/media/blue_12tb/shared"
  movies: "/media/blue_12tb/movies"
```

## 2. Create `inventories/bluefunk.ini` - Should be done by Proxmox automatically

Define the new VMs and project-specific variables. Ensure the group name ends in `_vms` to satisfy the DNS and NFS logic:

```ini
[bluefunk_vms:children]
brownfunk-nas-02
brownfunk-media-02

[bluefunk_vms:vars]
project_dir=bluefunk
trusted_network="192.168.8.0/24"
nfs_allowed_ips="192.168.8.200 192.168.8.50"
```

## 3. Directory Structure

Ensure your docker-compose files exist in the expected path:

```
~/github_repo/dotfiles/docker_compose/bluefunk/
```

---

## 🏗️ Architecture Overview

* The Data Core (*-nas-*): Manages the 4x LUKS2 encrypted physical HDDs. Acts as the primary storage provider via NFS.

* The Gateway *-net-*): Handles external connectivity and Tailscale subnet routing for the rest of the fleet.

* The Workloads (*-media-*,*-dev-*): Specialised compute nodes. They consume storage from the Data Core and provide services (Docker/Homebrew) to the network.


---

## ✨ Final Polish: The "Quick Check" Command

If you ever doubt your permissions, add this to your **Useful Commands** section:

```bash
# Check what the NAS thinks it is exporting:
ansible nas_servers -m shell -a "exportfs -v"
```

