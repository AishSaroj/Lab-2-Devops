# ==============================
# Stage 1: Build Stage
# ==============================
FROM node:18-alpine AS builder

# Set working directory
WORKDIR /app

# Copy package files first (leverages Docker layer caching)
COPY package*.json ./

# Install production dependencies only (no jest/nodemon in the image)
RUN npm ci --omit=dev

# ==============================
# Stage 2: Production Stage
# ==============================
FROM node:18-alpine AS production

# Image metadata labels
LABEL maintainer="DevOps Lab 2"
LABEL version="1.0"
LABEL description="Node.js Express App - Lab 2 Kubernetes Deployment"

# Build-time version (docker build --build-arg APP_VERSION=v2 ...)
ARG APP_VERSION=v1

# Set environment variables
ENV NODE_ENV=production
ENV PORT=3000
ENV APP_VERSION=${APP_VERSION}

# Create non-root user for security (principle of least privilege)
RUN addgroup -g 1001 -S nodejs && \
    adduser -S nodeuser -u 1001

# Set working directory
WORKDIR /app

# Copy only production dependencies from builder stage.
# --chown sets ownership while copying; a separate "RUN chown -R" would
# duplicate every file into an extra layer and bloat the image.
COPY --chown=nodeuser:nodejs --from=builder /app/node_modules ./node_modules

# Copy application source code
COPY --chown=nodeuser:nodejs src/ ./src/
COPY --chown=nodeuser:nodejs package*.json ./

# Drop root privileges
USER nodeuser

# Expose application port
EXPOSE 3000

# Health check — used by both Docker and Kubernetes liveness probes
HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
  CMD wget --no-verbose --tries=1 --spider http://localhost:3000/health || exit 1

# Start the application
CMD ["node", "src/app.js"]
