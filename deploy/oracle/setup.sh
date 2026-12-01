#!/usr/bin/env bash
#
# deploy-oracle.sh — Déploiement PATRIA sur VM Oracle Cloud (OCI) Always Free
#
# Usage sur la VM (Ubuntu 22.04/24.04, ARM ou AMD) :
#   git clone https://github.com/SENOUKomiGodwin/PATRIA.git patria && cd patria
#   bash deploy/oracle/setup.sh [IP_PUBLIQUE]
#
# Sans argument, l'IP publique est détectée automatiquement.
#
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_DIR"

PUBLIC_IP="${1:-$(curl -fsS --max-time 10 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')}"
echo "==> IP publique détectée : $PUBLIC_IP"

echo "==> [1/6] Vérification de Docker"
if ! command -v docker >/dev/null 2>&1; then
    echo "Docker absent : installation..."
    sudo apt-get update
    sudo apt-get install -y ca-certificates curl gnupg git
    sudo install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    sudo chmod a+r /etc/apt/keyrings/docker.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
        | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
    sudo apt-get update
    sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    sudo usermod -aG docker "$USER"
    echo "Docker installé. Reconnectez-vous (ou 'newgrp docker') puis relancez :"
    echo "  bash deploy/oracle/setup.sh $PUBLIC_IP"
    exit 0
fi

echo "==> [2/6] Fichier .env"
if [ ! -f .env ]; then
    cp deploy/oracle/.env.example .env
    sed -i "s|CHANGE_ME_IP_PUBLIQUE|$PUBLIC_IP|g" .env

    PG_PASS="$(openssl rand -hex 24)"
    JWT_SECRET="$(openssl rand -hex 32)"
    FE_KEY="base64:$(openssl rand -base64 32)"

    sed -i "s|CHANGE_ME_MOT_DE_PASSE_FORT|$PG_PASS|" .env
    sed -i "s|CHANGE_ME_JWT_SECRET_64_HEX|$JWT_SECRET|" .env
    sed -i "s|CHANGE_ME_FRONTEND_APP_KEY_BASE64|$FE_KEY|" .env

    echo "Secrets générés dans .env (mot de passe PG : $PG_PASS — à conserver !)"
else
    echo ".env existe déjà : conservé"
fi

echo "==> [3/6] Build et démarrage des conteneurs"
docker compose up -d --build

echo "==> [4/6] Attente PostgreSQL"
i=0
until docker compose exec -T postgres pg_isready -U patrimoine_user >/dev/null 2>&1 || [ $i -ge 30 ]; do
    sleep 2; i=$((i+1))
done

echo "==> [5/6] Migrations"
sleep 5
for svc in auth-service asset-service movement-service inventory-service maintenance-service reporting-service frontend; do
    docker compose exec -T "$svc" php artisan migrate --force || echo "  ⚠ migrate $svc a échoué"
done

echo "==> [6/6] Seeders démo"
for svc in auth-service asset-service movement-service inventory-service maintenance-service reporting-service; do
    docker compose exec -T "$svc" php artisan db:seed --force || \
        echo "  ⚠ seed $svc ignoré"
done

echo ""
echo "Terminé. PATRIA est disponible sur :"
echo "  http://$PUBLIC_IP"
echo "  https://$PUBLIC_IP  (si ports 80/443 ouverts + certificat à configurer)"
echo ""
echo "Connexion : admin@patria.gov / Password123!"
echo "Logs : docker compose logs -f gateway"
