FROM node:22-alpine

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci

COPY . .

ENV NODE_ENV=production
ENV PORT=8080
ENV FLY_LIVE_ACTIVITY_SCHEDULER=1

EXPOSE 8080

CMD ["npm", "start"]
