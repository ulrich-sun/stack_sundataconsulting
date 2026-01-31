#!/bin/bash

set -e  # Arrête le script si une commande échoue

ENABLE_ZSH=true

# Mise à jour du système
sudo apt update
sudo apt upgrade -y

# Installation des paquets nécessaires
sudo apt install -y apt-transport-https ca-certificates curl

# Installation de Docker
sudo apt install -y docker.io
sudo systemctl start docker
sudo systemctl enable docker

# Installation de K3s
curl -sfL https://get.k3s.io | sh -
sudo chmod 644 /etc/rancher/k3s/k3s.yaml
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
sudo systemctl enable k3s
sudo systemctl start k3s

# Configuration de kubectl
mkdir -p ~/.kube                                # Correction : inutile d'utiliser sudo ici
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown $(whoami):$(whoami) ~/.kube/config

# Installation de kubectx et kubens
sudo snap install kubectx --classic
sudo snap install kubens --classic

# Installation et configuration de zsh si activé
if [[ -n "$ENABLE_ZSH" && "$ENABLE_ZSH" == "true" ]]; then
    echo "Nous allons installer zsh"
    sudo apt -y install zsh git

    USER=$(whoami)
    echo "$USER" | sudo chsh -s /bin/zsh "$USER"

    # Installation de Oh My Zsh
    su - "$USER" -c 'echo "Y" | sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"'

    # Installation du plugin zsh-syntax-highlighting
    su - "$USER" -c "git clone https://github.com/zsh-users/zsh-syntax-highlighting.git \${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting"

    # Configuration de zsh
    ZSHRC_FILE="/home/$USER/.zshrc"
    sed -i 's/^plugins=/#&/' "$ZSHRC_FILE"
    echo "plugins=(git colored-man-pages aliases copyfile copypath zsh-syntax-highlighting jsontools)" >> "$ZSHRC_FILE"
    sed -i "s/^ZSH_THEME=.*/ZSH_THEME='agnoster'/g" "$ZSHRC_FILE"
else
    echo "Zsh n'est pas activé pour cette machine."
fi

# Affichage de l'adresse IP
IP_ADDRESS=$(ip -f inet addr show | grep -Po 'inet \K[\d.]+')
echo "Pour ce stack, vous utiliserez l'adresse IP : $IP_ADDRESS"

# Configuration de MOTD (Message of the Day)
RAW_URL="https://raw.githubusercontent.com/ulrich-sun/stack_sundataconsulting/main/motd"
DESTINATION="/etc/motd"
curl -fsSL "$RAW_URL" -o "$DESTINATION"
sudo chmod 644 "$DESTINATION"
