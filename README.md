# jenkins-agent-php

Agent Jenkins JNLP avec PHP + Composer, sur le même modèle que
[jenkins-agent-rails](https://github.com/tititoof/jenkins-agent-rails) et
[jenkins-agent-vuejs](https://github.com/tititoof/jenkins-agent-vuejs).

## Fichier `jenkins-agent` manquant

Ce Dockerfile réutilise le script `jenkins-agent` (l'entrypoint JNLP) — copie-le
tel quel depuis `jenkins-agent-rails` ou `jenkins-agent-vuejs`, il est identique
d'un agent à l'autre (aucune logique spécifique au langage dedans).

```bash
curl -o jenkins-agent https://raw.githubusercontent.com/tititoof/jenkins-agent-rails/main/jenkins-agent
chmod +x jenkins-agent
```

## Build & push vers Vault (registry privé)

```bash
docker build -t vault.tondomaine.tld/jenkins-agent-php:latest .
docker push vault.tondomaine.tld/jenkins-agent-php:latest
```