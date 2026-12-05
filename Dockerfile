FROM node:24-alpine
RUN apk add --no-cache font-dejavu
WORKDIR /app/server
COPY server/package*.json ./
RUN npm ci --omit=dev
COPY server/ ./
COPY docs/workout-bundle.schema.json /app/docs/workout-bundle.schema.json
COPY App/Assets.xcassets/AppIcon.appiconset/AppIcon.png /app/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png
COPY App/Assets.xcassets/ShareLogo.imageset/ShareLogo.png /app/App/Assets.xcassets/ShareLogo.imageset/ShareLogo.png
RUN mkdir -p /app/data && chown node:node /app/data
USER node
ENV NODE_ENV=production PORT=3000 DATA_DIR=/app/data
EXPOSE 3000
CMD ["node", "index.js"]
