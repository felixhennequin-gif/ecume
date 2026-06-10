#!/bin/bash
set -e

# pm2 est installé dans ~/.local/bin (pas dans le PATH système)
export PATH="$HOME/.local/bin:$PATH"

APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LOG_FILE="$APP_DIR/logs/deploy.log"
NTFY_TOPIC="$(cat "$HOME/.config/ntfy/topic" 2>/dev/null || true)"

alert() {
  [ -n "$NTFY_TOPIC" ] && curl -fsS -m 10 \
    -H "Title: Deploy Écume : ECHEC" -H "Priority: high" -H "Tags: rotating_light" \
    -d "$1 (voir $LOG_FILE)" "https://ntfy.sh/$NTFY_TOPIC" >/dev/null 2>&1
}
trap 'alert "deploy interrompu (ligne $LINENO)"' ERR

echo "=== Déploiement $(date) ===" >> "$LOG_FILE"

cd "$APP_DIR"

# main = prod (cf CLAUDE.md : on déploie en mergeant dev -> main).
# ATTENTION : reset --hard écrase toute modif locale non commitée.
git fetch origin main >> "$LOG_FILE" 2>&1
git checkout main >> "$LOG_FILE" 2>&1
git reset --hard origin/main >> "$LOG_FILE" 2>&1

# Install des dépendances backend (production uniquement)
cd backend
npm ci --omit=dev >> "$LOG_FILE" 2>&1

# Migrations Prisma puis regénération du client
npx prisma migrate deploy >> "$LOG_FILE" 2>&1
npx prisma generate >> "$LOG_FILE" 2>&1

# Build du frontend React
# --include=dev obligatoire : NODE_ENV=production est global sur ce serveur
# et ferait sauter les devDependencies (vite) nécessaires au build.
cd "$APP_DIR/frontend"
npm ci --include=dev >> "$LOG_FILE" 2>&1
npm run build >> "$LOG_FILE" 2>&1

cd "$APP_DIR"

# Redémarrer uniquement l'API (inclut le frontend statique dans dist/)
# NE PAS redémarrer webhook ni cloudflared (boucle infinie)
pm2 restart ecume-api >> "$LOG_FILE" 2>&1

# Healthcheck post-deploy : l'API doit répondre 200 sous 30s, sinon alerte.
code=000
for i in $(seq 1 30); do
  code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:3000/api/health || true)
  [ "$code" = "200" ] && break
  sleep 1
done
if [ "$code" != "200" ]; then
  echo "=== HEALTHCHECK FAILED (HTTP $code) $(date) ===" >> "$LOG_FILE"
  alert "healthcheck post-deploy KO (HTTP $code) — rollback : git reset --hard <commit-precedent> puis bash scripts/deploy.sh"
  exit 1
fi

echo "=== Déploiement terminé (healthcheck OK) $(date) ===" >> "$LOG_FILE"
