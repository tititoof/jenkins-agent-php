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

ARG version=3107.v665000b_51092-4-jdk11
FROM jenkins/agent:$version
ARG version
LABEL Description="This is a base image, which allows connecting Jenkins agents via JNLP protocols" Vendor="Jenkins project" Version="$version"

USER root

# Paquets système + PHP (version Debian par défaut de l'image jenkins/agent, actuellement
# PHP 8.2 sur Bookworm). Pour pinner une version précise (8.3, 8.4...), ajouter le dépôt
# sury.org avant ce bloc — voir la note en bas de fichier.
RUN apt-get update && \
    apt-get upgrade -y && \
    apt-get install -y --no-install-recommends \
      curl git openssh-server openjdk-11-jre-headless sudo gnupg gnupg2 \
      ca-certificates lsb-release unzip zip build-essential \
      php-cli php-common php-curl php-mbstring php-xml php-zip \
      php-mysql php-pgsql php-sqlite3 php-gd php-intl php-bcmath \
      php-opcache php-readline php-xdebug

RUN mkdir /var/run/sshd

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

USER ${user}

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