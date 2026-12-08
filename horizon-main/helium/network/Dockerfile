FROM node:22-alpine
WORKDIR /app/party
COPY party/package*.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund && mkdir /var/lib/helium && chown node:node /var/lib/helium
COPY party/directory.mjs party/store.mjs party/merchant.mjs party/room.mjs party/game-link.mjs ./
COPY party/cosmetics ./cosmetics
COPY party/shop ./shop
COPY brand/mark-256.png ../brand/mark-256.png
USER node
ENV HELIUM_DIRECTORY_DATA=/var/lib/helium
CMD ["node","directory.mjs"]
