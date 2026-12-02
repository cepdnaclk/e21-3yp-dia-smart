# Dia-Smart web dashboard image for the local stack (replaces Amplify).
# Build context: frontend/web-dashboard. Pick a target with WEB_BUILD in local/.env.

# ---- Build dist/ inside Docker (used only by runtime-source) ---------------------
FROM node:22-alpine AS build
WORKDIR /src
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY . .
RUN npm run build -- --mode exhibition

# ---- Shared runtime base ------------------------------------------------------------
FROM nginx:alpine AS runtime-base
# nginx config is mounted from local/nginx/default.conf by docker-compose.
EXPOSE 80

# ---- dist/ built on the laptop: run `npm run build -- --mode exhibition` first ---------
FROM runtime-base AS runtime-prebuilt
COPY dist/ /usr/share/nginx/html/

# ---- dist/ built inside Docker -------------------------------------------------------
FROM runtime-base AS runtime-source
COPY --from=build /src/dist/ /usr/share/nginx/html/
