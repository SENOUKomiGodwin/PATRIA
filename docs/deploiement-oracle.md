# Déploiement PATRIA sur Oracle Cloud (OCI)

Guide complet pour héberger PATRIA sur une VM Oracle Cloud **Always Free**.

## 1. Créer le compte Oracle Cloud

1. Aller sur https://www.oracle.com/cloud/free/
2. Cliquer **Start for free** → créer un compte (carte bancaire requise pour vérification, non débitée sur le tier gratuit)
3. Choisir la **région** la plus proche (ex : Frankfurt pour l'Europe, ou une région où le tier ARM est disponible)

## 2. Créer la VM (Compute Instance)

Console OCI → **Compute** → **Instances** → **Create instance** :

| Champ | Valeur |
|-------|--------|
| Name | `patria` |
| Image | **Ubuntu 22.04** (ou 24.04) — ⚠️ éviter Oracle Linux si tu préfères `apt` |
| Shape | **VM.Standard.A1.Flex** (ARM Ampere — Always Free : jusqu'à 4 OCPU / 24 Go RAM) |
| OCPUs | `4` |
| Memory | `24` Go |
| Networking | VCN existant ou nouveau + **assign public IPv4** ✅ |
| SSH keys | **Generate a key pair for me** → télécharger la clé privée `.key` |

> 💡 Le shape A1.Flex est gratuit à vie. Si "out of capacity" lors de la création, réessayer dans une autre zone ou à un autre moment.

### Ouvrir les ports dans la Security List

Instance → sous-réseau → **Security List** → **Add Ingress Rules** :

| Source CIDR | Port |
|-------------|------|
| `0.0.0.0/0` | `22` (SSH) |
| `0.0.0.0/0` | `80` (HTTP) |
| `0.0.0.0/0` | `443` (HTTPS, optionnel) |

### Pare-feu interne Ubuntu (important !)

OCI ajoute ses propres règles iptables. Après le premier SSH :

```bash
sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 80 -j ACCEPT
sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 443 -j ACCEPT
sudo netfilter-persistent save   # ou : sudo apt install iptables-persistent
```

## 3. Se connecter en SSH

Depuis Windows (PowerShell) :

```powershell
# Clé téléchargée : C:\Users\ADN\Downloads\ssh-key-....key
# Si erreur de permission : icacls pour restreindre
icacls "C:\Users\ADN\Downloads\ssh-key-....key" /inheritance:r /grant:r "%USERNAME%:R"

ssh -i "C:\Users\ADN\Downloads\ssh-key-....key" ubuntu@<IP_PUBLIQUE>
```

## 4. Déployer

Sur la VM :

```bash
sudo apt-get update && sudo apt-get install -y git curl

git clone https://github.com/SENOUKomiGodwin/PATRIA.git patria
cd patria

bash deploy/oracle/setup.sh            # IP détectée auto
# ou : bash deploy/oracle/setup.sh 129.150.x.x
```

Le script :
1. Installe Docker + Compose si absent (puis demande de relancer une fois)
2. Génère `.env` avec secrets aléatoires et `APP_URL=http://<IP>`
3. `docker compose up -d --build` (PostgreSQL 16 + 6 API + frontend + gateway nginx)
4. Migrations + seeders démo

## 5. Vérifier

```bash
curl -I http://<IP_PUBLIQUE>/login     # doit répondre 200
docker compose ps                       # 9 conteneurs Up
```

Connexion : `admin@patria.gov` / `Password123!`

## 6. Domaine + HTTPS (optionnel)

- **DuckDNS** (gratuit) : créer un sous-domaine pointant vers l'IP → mettre à jour `APP_URL`/`CORS_ALLOWED_ORIGINS` dans `.env` → `docker compose up -d`
- **HTTPS** : installer Caddy en frontal ou utiliser nginx + certbot (port 443)

## 7. Exploitation

```bash
cd patria
docker compose logs -f gateway        # logs passerelle
docker compose restart <service>      # redémarrer un service
docker compose down && docker compose up -d   # redéploiement
sudo docker run --rm -v patria_patria-postgres-data:/data -v $PWD:/backup alpine tar czf /backup/pg_$(date +%F).tar.gz -C /data .  # backup DB
```

> L'IP publique OCI change si la VM est arrêtée (sauf IP élastique facturée ~0,5$/mois — préférable de prendre l'IP élastique ou un domaine DuckDNS).
