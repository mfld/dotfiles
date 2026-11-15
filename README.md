# bootstrap

sample usage without extra options.
```sh
curl https://raw.githubusercontent.com/mfld/dotfiles/refs/heads/main/fedora/install.sh | sh
```

WITH AUTOFS
```sh
curl https://raw.githubusercontent.com/mfld/dotfiles/refs/heads/main/fedora/install.sh | AUTOFS="server.example:/volume" sh
```
NFS-shares are then available under `/n/<path>`.

**NOTE:** Ensure your local UID corresponds to that of your NAS (NFS).

WITH SYNOLOGY DRIVE
sample usage to setup autofs and synology drive service.
```sh
curl https://raw.githubusercontent.com/mfld/dotfiles/refs/heads/main/fedora/install.sh | SYNDRIVE=1 sh
```
`SYNDRIVE=1` or `SYNDRIVE=true` is used to install synology drive and start the service at login.

After setup, create symlinks to the Synology Drive folder for sensitive files.

Sample on fresh install.
```sh
cd # go to home directory
mv Documents drive/
mv .bashrc drive/bashrc
mv .bash_history drive/bash_history
```

Sample when Synology drive already holds your files and folders.
```sh
cd # go to home directory
rmdir Documents
rmdir .ssh
rm bashrc bash_history
```

Create symlinks
```sh
ln -s ~/drive/podman/systemd ~/.config/containers/systemd
ln -s ~/drive/dotfiles/bashrc ~/.bashrc
ln -s ~/drive/dotfiles/bash_history ~/.bash_history
ln -s ~/drive/dotfiles/ssh ~/.ssh
ln -s ~/drive/documents ~/.Documents
ln -s ~/drive/dotfiles/user-tmpfiles.d/custom.conf ~/.config/user-tmpfiles.d/custom.conf
ln -s ~/drive/dotfiles/gitconfig ~/.gitconfig
```

Setup systemd
```sh
systemctl --user daemon-reload
systemctl --user restart systemd-tmpfiles-clean.service
systemd-tmpfiles --user --boot --remove --create
```