# Jenkins agent for PHP / Laravel builds: PHP from sury.org, Composer, Node from NodeSource (asset build)
# and Trivy (filesystem / image scans). No image builder yet: see the AXN notes.
ARG version=latest-jdk25
FROM jenkins/agent:$version
ARG version
ARG PHP_VERSION=8.4
ARG NODE_MAJOR=22
ARG TRIVY_VERSION=0.71.2
LABEL Description="Jenkins agent: PHP ${PHP_VERSION}, Composer, Node ${NODE_MAJOR}, Trivy" Vendor="Jenkins project" Version="$version"

USER root

# sury.org gives a pinned PHP minor on top of Debian's default one
RUN apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates curl gnupg lsb-release && \
    curl -sSLo /usr/share/keyrings/deb.sury.org-php.gpg https://packages.sury.org/php/apt.gpg && \
    echo "deb [signed-by=/usr/share/keyrings/deb.sury.org-php.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" \
      > /etc/apt/sources.list.d/php.list && \
    curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash -

RUN apt-get update && \
    apt-get upgrade -y && \
    apt-get install -y --no-install-recommends \
      git unzip zip build-essential \
      php${PHP_VERSION}-cli php${PHP_VERSION}-curl php${PHP_VERSION}-mbstring php${PHP_VERSION}-xml \
      php${PHP_VERSION}-zip php${PHP_VERSION}-mysql php${PHP_VERSION}-pgsql php${PHP_VERSION}-sqlite3 \
      php${PHP_VERSION}-gd php${PHP_VERSION}-intl php${PHP_VERSION}-bcmath php${PHP_VERSION}-redis \
      php${PHP_VERSION}-pcov \
      nodejs && \
    update-alternatives --set php /usr/bin/php${PHP_VERSION} && \
    rm -rf /var/lib/apt/lists/*


# Trivy
RUN curl -sSL "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz" \
      | tar -xz -C /usr/local/bin trivy && \
    trivy --version

# Gitleaks (secret detection), pinned version and verified checksum
ARG GITLEAKS_VERSION=8.30.1
RUN cd /tmp && \
    curl -sSLO "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz" && \
    curl -sSLO "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_checksums.txt" && \
    grep " gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz$" gitleaks_${GITLEAKS_VERSION}_checksums.txt | sha256sum -c - && \
    tar -xzf gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz -C /usr/local/bin gitleaks && \
    rm -f /tmp/gitleaks_* && \
    gitleaks version

# GitHub SSH host key (private packages and repositories), checked against the fingerprint GitHub publishes
RUN ssh-keyscan -t ed25519 github.com > /etc/ssh/ssh_known_hosts 2>/dev/null && \
    ssh-keygen -lf /etc/ssh/ssh_known_hosts | grep -q 'SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU'

ARG user=jenkins
COPY jenkins-agent /usr/local/bin/jenkins-agent
RUN chmod +x /usr/local/bin/jenkins-agent && \
    ln -s /usr/local/bin/jenkins-agent /usr/local/bin/jenkins-slave

# Composer
RUN curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer && \
    composer --version

# Global quality tools (projects bring their own phpunit/pest/larastan through composer.json)
RUN composer global require --no-progress \
      squizlabs/php_codesniffer \
      phpstan/phpstan \
    && echo 'export PATH="$PATH:/home/jenkins/.config/composer/vendor/bin"' >> /home/jenkins/.bashrc

# MySQL 8.4 LTS from the official repo (Debian only ships MariaDB, and the projects' migrations rely on
# MySQL). Used by the test stage: the agent is disposable (one container per build), so each build has its
# own database. The service is not started at build time and the jenkins user has no sudo: agent-entrypoint
# starts it as jenkins on a temporary datadir (start-mysql). GPG key fingerprint checked at build time.
ARG MYSQL_GPG_FPR=BCA43417C3B485DD128EC6D4B7B3B788A8D3785C
RUN curl -sSLo /tmp/mysql.asc https://repo.mysql.com/RPM-GPG-KEY-mysql-2025 && \
    gpg --show-keys --with-colons /tmp/mysql.asc | grep -q "^fpr:::::::::${MYSQL_GPG_FPR}:" && \
    gpg --dearmor -o /usr/share/keyrings/mysql.gpg /tmp/mysql.asc && \
    rm -f /tmp/mysql.asc && \
    echo "deb [signed-by=/usr/share/keyrings/mysql.gpg] https://repo.mysql.com/apt/debian $(lsb_release -sc) mysql-8.4-lts mysql-tools" \
      > /etc/apt/sources.list.d/mysql.list && \
    printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d && chmod +x /usr/sbin/policy-rc.d && \
    apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends mysql-community-server mysql-community-client && \
    rm -f /usr/sbin/policy-rc.d && \
    rm -rf /var/lib/apt/lists/* && \
    mysqld --version

# Throwaway MySQL for the test stages, started before the agent (see start-mysql)
COPY start-mysql agent-entrypoint /usr/local/bin/
RUN chmod +x /usr/local/bin/start-mysql /usr/local/bin/agent-entrypoint

USER ${user}

ENTRYPOINT ["agent-entrypoint"]
