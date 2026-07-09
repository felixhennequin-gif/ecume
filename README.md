<p align="center">
  <img src="brand/ecume-logo-light.svg#gh-light-mode-only" alt="Écume" width="220" />
  <img src="brand/ecume-logo-dark.svg#gh-dark-mode-only" alt="Écume" width="220" />
</p>

<p align="center">
  <strong>Réseau social de recettes de cocktails</strong> — catalogue, publication communautaire,
  recherche full-text, feed social et API publique.<br>
  En production sur <a href="https://cocktail-app.fr">cocktail-app.fr</a>
  · <a href="https://cocktail-app.fr/api-docs">Documentation API interactive</a>
</p>

<p align="center">
  <a href="https://github.com/felixhennequin-gif/ecume/actions/workflows/ci.yml"><img src="https://github.com/felixhennequin-gif/ecume/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/licence-MIT-blue.svg" alt="Licence MIT" />
  <img src="https://img.shields.io/badge/node-%3E%3D22-brightgreen.svg" alt="Node >= 22" />
</p>

---

## Sommaire

- [Aperçu](#aperçu)
- [Fonctionnalités](#fonctionnalités)
- [Stack technique](#stack-technique)
- [Architecture](#architecture)
- [Installation (développement)](#installation-développement)
- [Tests](#tests)
- [Déploiement](#déploiement)
- [Documentation API](#documentation-api)
- [Structure du dépôt](#structure-du-dépôt)
- [Licence](#licence)

---

## Aperçu

**Écume** est une application web full-stack de recettes de cocktails, pensée à la fois comme
un catalogue et comme un petit réseau social : les utilisateurs publient leurs recettes (modérées
avant mise en ligne), s'abonnent les uns aux autres, notent, commentent et suivent un feed
d'activité. Une **API REST publique versionnée** (`/api/v1`) expose le catalogue en lecture,
avec quotas et clés API.

Le projet est en production réelle sur [cocktail-app.fr](https://cocktail-app.fr) (Nginx +
Cloudflare Tunnel), et sert de vitrine technique : Express 5, Prisma 7, PostgreSQL, cache Redis,
authentification JWT à rotation de refresh tokens, recherche plein texte PostgreSQL, notifications
Web Push, et une suite de **~290 tests** (Jest + Supertest) exécutée en CI.

### Captures d'écran

| Accueil | Catalogue |
|---------|-----------|
| ![Accueil](docs/screenshots/accueil.png) | ![Catalogue](docs/screenshots/catalogue.png) |

> D'autres captures (détail de recette, feed, profil, mode soirée…) peuvent être ajoutées
> dans [`docs/screenshots/`](docs/screenshots/).

---

## Fonctionnalités

**Catalogue & recherche**
- Catalogue de recettes avec ingrédients, étapes, tags, catégories, difficulté et temps de préparation
- Recherche plein texte PostgreSQL (`tsvector`) et filtres combinables (catégorie, tags, note minimale, temps max, difficulté, tri)
- Pagination sur tous les listings

**Social**
- Publication de recettes par les utilisateurs, avec modération (statut `PENDING` → `PUBLISHED`)
- Favoris, notes (1–5), commentaires
- Abonnements entre utilisateurs et **feed** des recettes des personnes suivies
- Notifications in-app + **Web Push** (nouveaux abonnés, activité)
- Badges / achievements, techniques de bar, glossaire, substitutions d'ingrédients

**Comptes & sécurité**
- Authentification JWT + **rotation de refresh tokens** (familles de tokens, révocation)
- Vérification d'email et réinitialisation de mot de passe (emails transactionnels via Resend)
- Rôles `USER` / `ADMIN`, plans `FREE` / `PREMIUM`
- Rate limiting différencié (auth strict, général souple, API v1 par palier)
- Validation systématique des entrées (Zod), en-têtes de sécurité (Helmet)

**API publique**
- API REST versionnée `/api/v1` (lecture du catalogue), quotas par IP ou par clé API
- Documentation interactive en ligne — voir [Documentation API](#documentation-api)

**Divers**
- Export PDF de recettes (`pdfkit`), génération d'images/OG cards (`sharp`)
- Internationalisation front (fr / en) via `react-i18next`

---

## Stack technique

| Couche | Technologie |
|--------|-------------|
| Frontend | React 19 · Vite 7 · React Router 7 · Tailwind v4 · react-i18next |
| Backend | Node.js (≥ 22) · Express 5 |
| ORM | Prisma 7 (`@prisma/adapter-pg`) |
| Base de données | PostgreSQL |
| Cache | Redis (`ioredis`, dégradation gracieuse si indisponible) |
| Authentification | JWT (`jsonwebtoken`) + `bcrypt` + rotation de refresh tokens |
| Validation | Zod |
| Emails | Resend |
| Push | Web Push API (`web-push` / VAPID) |
| Rate limiting | `express-rate-limit` |
| Export / images | `pdfkit`, `sharp` |
| Tests | Jest + Supertest (~290 tests) |
| CI | GitHub Actions (lint + tests, services Postgres 16 + Redis 7) |

---

## Architecture

Vue d'ensemble des couches (détail complet et flux de requêtes dans
[`docs/architecture.md`](docs/architecture.md)) :

```
┌──────────────────────────────────────────────────────────┐
│  NAVIGATEUR — React 19 + Vite + Tailwind v4               │
│  AuthContext (JWT) · authFetch() · i18n fr/en             │
└───────────────────────────┬──────────────────────────────┘
                            │  HTTP / JSON   (/api/* → proxy Vite en dev)
                            ▼
┌──────────────────────────────────────────────────────────┐
│  EXPRESS 5  (backend/src/index.js)                        │
│  Helmet · CORS · rate limiting · uploads statiques        │
│  Auth : requireAuth / requireAdmin / optionalAuth (JWT)   │
│  Routes → controllers :                                   │
│    /auth /recipes /categories /favorites /ratings         │
│    /comments /users /feed /notifications /api/v1 …        │
│  Validation Zod · gestion d'erreurs centralisée           │
└─────────┬───────────────────────────────┬────────────────┘
          │                               │
          ▼                               ▼
┌───────────────────┐        ┌─────────────────────────────┐
│  REDIS (ioredis)  │        │  PRISMA 7 (adapter-pg)       │
│  Cache GET :      │        │  33 modèles, transactions    │
│   /recipes[/:id]  │        │  pour opérations multi-modèle│
│   /categories     │        └──────────────┬──────────────┘
│  TTL 60–300 s     │                       │
│  invalidation sur │                       ▼
│  mutation         │        ┌─────────────────────────────┐
└───────────────────┘        │  POSTGRESQL                 │
                             │  Full-text (tsvector),      │
                             │  index métier, cascades     │
                             └─────────────────────────────┘
```

**Points d'architecture notables**
- **Cache Redis en dégradation gracieuse** : si Redis est absent, l'app fonctionne sans cache
  (voir [`docs/decisions/ADR-001-redis-cache.md`](docs/decisions/ADR-001-redis-cache.md)).
- **Rotation de refresh tokens** par familles : un refresh token consommé invalide sa famille,
  ce qui détecte le rejeu d'un token volé.
- **Recherche plein texte** côté PostgreSQL (`searchVector`) plutôt qu'un moteur externe.
- **Modération intégrée** : les recettes créées par un `USER` passent en `PENDING` ; un `ADMIN`
  publie directement.

---

## Installation (développement)

### Prérequis

- **Node.js ≥ 22**
- **PostgreSQL** (deux bases : une de dev, une de test)
- **Redis** (optionnel en dev — l'app tourne sans, sans cache)

### 1. Cloner et installer

```bash
git clone https://github.com/felixhennequin-gif/ecume.git
cd ecume

# Backend
cd backend
npm install

# Frontend
cd ../frontend
npm install
```

### 2. Configurer l'environnement

Copier les fichiers d'exemple et renseigner les valeurs réelles :

```bash
cp backend/.env.example backend/.env
cp frontend/.env.example frontend/.env
```

Voir [`backend/.env.example`](backend/.env.example) pour la description de chaque variable
(base de données, JWT, Resend, VAPID, rate limiting…). Générer les secrets aléatoires avec :

```bash
node -e "console.log(require('crypto').randomBytes(64).toString('hex'))"   # JWT_SECRET
npx web-push generate-vapid-keys                                            # clés VAPID
```

### 3. Préparer la base de données

```bash
cd backend
npm run prisma:generate      # génère le client Prisma
npm run prisma:migrate       # applique les migrations
npm run prisma:seed          # jeu de données de base (10 cocktails + tags)
# variantes : npm run seed:realistic | seed:big | seed:badges | seed:techniques
```

### 4. Lancer en dev

```bash
# Terminal 1 — API (port 3000)
cd backend && npm run dev

# Terminal 2 — Frontend (port 5173, proxy /api → backend)
cd frontend && npm run dev
```

Le front est alors disponible sur `http://localhost:5173`.

---

## Tests

Suite backend **Jest + Supertest** (~290 tests répartis sur 33 fichiers), exécutée aussi en CI
sur chaque push/PR (`main`, `dev`) avec des services PostgreSQL 16 et Redis 7.

```bash
cd backend
npm test            # suite complète (--runInBand)
npm run test:watch  # mode watch
npm run lint        # ESLint
```

Les tests utilisent la base pointée par `DATABASE_TEST_URL` (jamais celle de dev/prod).

---

## Déploiement

Écume est déployé sur un serveur Debian, exposé via **Nginx + Cloudflare Tunnel** (TLS géré
par Cloudflare), les processus étant supervisés par **PM2**. Le déploiement est déclenché par un
webhook GitHub sur `main` :

```
push main  →  webhook  →  scripts/deploy.sh  →  pull + build front + migrate + reload PM2
```

En résumé, pour un déploiement type sur son propre serveur :

1. Provisionner PostgreSQL + Redis, renseigner `backend/.env` (voir `.env.example`).
2. `cd backend && npm ci --omit=dev && npm run prisma:migrate deploy`
3. `cd frontend && npm ci && npm run build` (sert `frontend/dist` via Nginx)
4. Démarrer l'API avec PM2 (`pm2 start src/index.js --name ecume-api`).

> `NODE_ENV=production` fait sauter l'installation des `devDependencies` : utiliser
> `npm install --include=dev` si les outils de dev/test sont nécessaires sur le serveur.

---

## Documentation API

- **Documentation interactive en ligne** : [cocktail-app.fr/api-docs](https://cocktail-app.fr/api-docs)
- **Référence API** (endpoints, quotas, exemples) : [`docs/API.md`](docs/API.md)
  · version française : [`docs/API.fr.md`](docs/API.fr.md)

L'API publique `/api/v1` est accessible sans authentification (quota par IP) ; une clé API
(en-tête `X-API-Key`) relève les quotas.

---

## Structure du dépôt

```
ecume/
├── backend/            API Express 5
│   ├── prisma/         schéma (33 modèles), migrations, scripts de seed
│   ├── src/            routes, controllers, middleware, cache, rate limiter
│   └── tests/          Jest + Supertest (33 fichiers)
├── frontend/           SPA React 19 + Vite + Tailwind
├── docs/               architecture, ADR, référence API, captures d'écran
├── brand/              logos SVG
└── .github/workflows/  CI GitHub Actions
```

---

## Licence

Distribué sous licence **MIT** — voir [`LICENSE`](LICENSE).

Développé par [Félix Hennequin](https://github.com/felixhennequin-gif).
