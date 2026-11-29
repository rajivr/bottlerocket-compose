#!/bin/bash

yum install -y docker gcc git make lz4 patch

# `ssm-user` does not exist at this stage, so add `ec2-user` to `docker` group.
usermod -aG docker ec2-user
systemctl start docker

# rust
su - ec2-user -c "curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y"

# nvm, node and pi
su - ec2-user -c "curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.41.0/install.sh | bash"
su - ec2-user -c "nvm install 24"
su - ec2-user -c "npm install -g --ignore-scripts @earendil-works/pi-coding-agent"
su - ec2-user -c "pi install npm:pi-deepseek-search"

# uv and python
su - ec2-user -c "curl -LsSf https://astral.sh/uv/install.sh | sh"
su - ec2-user -c "uv python install 3.14 --default"
