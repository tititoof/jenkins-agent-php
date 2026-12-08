# The MIT License
#
# Copyright (c) 2015-2017, CloudBees, Inc.
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in
# all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
# THE SOFTWARE.

ARG version=latest-jdk25
FROM jenkins/agent:$version
ARG version
LABEL Description="This is a base image, which allows connecting Jenkins agents via JNLP protocols" Vendor="Jenkins project" Version="$version"

USER root

# Paquets système + PHP (version Debian par défaut de l'image jenkins/agent, actuellement
# PHP 8.4 sur Trixie). Pour pinner une version précise, ajouter le dépôt
# sury.org avant ce bloc — voir la note en bas de fichier.
RUN apt-get update && \
    apt-get upgrade -y && \
    apt-get install -y --no-install-recommends \
      curl git openssh-server sudo gnupg gnupg2 \
      ca-certificates lsb-release unzip zip build-essential \
      php-cli php-common php-curl php-mbstring php-xml php-zip \
      php-mysql php-pgsql php-sqlite3 php-gd php-intl php-bcmath \
      php-opcache php-readline php-xdebug

# MySQL 8.4 LTS (dépôt officiel : Debian ne fournit que MariaDB, or les migrations des projets
# s'appuient sur MySQL). Utilisé par les tests : l'agent est jetable (un conteneur par build),
# chaque build a donc sa propre base. Le service n'est pas démarré dans l'image : le Jenkinsfile
# du projet lance `sudo mysqld` dans son stage de tests. Clé GPG : empreinte vérifiée au build.
ARG MYSQL_GPG_FPR=BCA43417C3B485DD128EC6D4B7B3B788A8D3785C
RUN curl -sSLo /tmp/mysql.asc https://repo.mysql.com/RPM-GPG-KEY-mysql-2025 \
    && gpg --show-keys --with-colons /tmp/mysql.asc | grep -q "^fpr:::::::::${MYSQL_GPG_FPR}:" \
    && gpg --dearmor -o /usr/share/keyrings/mysql.gpg /tmp/mysql.asc \
    && rm -f /tmp/mysql.asc \
    && echo "deb [signed-by=/usr/share/keyrings/mysql.gpg] https://repo.mysql.com/apt/debian $(lsb_release -sc) mysql-8.4-lts mysql-tools" \
       > /etc/apt/sources.list.d/mysql.list \
    && printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d && chmod +x /usr/sbin/policy-rc.d \
    && apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends mysql-community-server mysql-community-client \
    && rm -f /usr/sbin/policy-rc.d \
    && rm -rf /var/lib/apt/lists/* \
    && mysqld --version

RUN mkdir -p /var/run/sshd

RUN echo "jenkins:jenkins" | chpasswd

RUN echo "jenkins ALL=(ALL) NOPASSWD: ALL" >> /etc/sudoers

ARG user=jenkins
COPY jenkins-agent /usr/local/bin/jenkins-agent
RUN chmod +x /usr/local/bin/jenkins-agent &&\
    ln -s /usr/local/bin/jenkins-agent /usr/local/bin/jenkins-slave

# Composer — équivalent PHP de bundler (Ruby) / npm (Node), gestionnaire de dépendances
RUN curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer && \
    composer --version

# Outils CI courants pour PHP (qualité/tests), installés globalement pour être
# disponibles sans dépendre du composer.json de chaque projet
RUN composer global require --no-progress \
      squizlabs/php_codesniffer \
      phpstan/phpstan \
    && echo 'export PATH="$PATH:/home/jenkins/.config/composer/vendor/bin"' >> /home/jenkins/.bashrc

# Gitleaks (détection de secrets), version figée et somme de contrôle vérifiée
ARG GITLEAKS_VERSION=8.30.1
RUN cd /tmp \
    && curl -sSLO https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz \
    && curl -sSLO https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_checksums.txt \
    && grep " gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz$" gitleaks_${GITLEAKS_VERSION}_checksums.txt | sha256sum -c - \
    && tar -xzf gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz -C /usr/local/bin gitleaks \
    && rm -f /tmp/gitleaks_* \
    && gitleaks version

# Trivy (scan de vulnérabilités), version figée et somme de contrôle vérifiée
ARG TRIVY_VERSION=0.74.0
RUN cd /tmp \
    && curl -sSLO https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz \
    && curl -sSLO https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_checksums.txt \
    && grep " trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz$" trivy_${TRIVY_VERSION}_checksums.txt | sha256sum -c - \
    && tar -xzf trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz -C /usr/local/bin trivy \
    && rm -f /tmp/trivy_* \
    && trivy --version

USER ${user}

# Base de vulnérabilités Trivy pré-téléchargée (reconstruire l'image pour suivre les nouvelles CVE)
RUN trivy fs --download-db-only --cache-dir /home/jenkins/.cache/trivy

ENTRYPOINT ["jenkins-agent"]

# ─────────────────────────────────────────────────────────────────────────
# Note — pinner une version précise de PHP (ex: 8.3) plutôt que la version
# par défaut de Debian : ajouter avant le bloc apt-get install ci-dessus :
#
#   RUN curl -sSLo /usr/share/keyrings/deb.sury.org-php.gpg https://packages.sury.org/php/apt.gpg && \
#       echo "deb [signed-by=/usr/share/keyrings/deb.sury.org-php.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" \
#         > /etc/apt/sources.list.d/php.list && \
#       apt-get update
#
# puis remplacer "php-cli" etc. par "php8.3-cli" etc. dans la liste de paquets.
# ─────────────────────────────────────────────────────────────────────────