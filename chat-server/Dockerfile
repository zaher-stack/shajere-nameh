FROM node:22-alpine
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev
COPY server.js schema.sql call.html ./
RUN mkdir -p /data/media
ENV NODE_ENV=production PORT=8080 HOST=0.0.0.0 MEDIA_DIR=/data/media
EXPOSE 8080
CMD ["node", "server.js"]
