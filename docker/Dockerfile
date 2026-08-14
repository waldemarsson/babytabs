# syntax=docker/dockerfile:1
# Single-container image: SvelteKit static build served by the .NET backend.
# Build (from repo root): docker build -f docker/Dockerfile .
# Run:                    docker run -p 8080:8080 <image>

# ---- Stage 1: SvelteKit static build ----------------------------------------------------
# Writes straight into backend/BabyTabs.Api/wwwroot (see frontend/vite.config.ts adapter-static
# config) so the backend stage below just needs to publish normally — no extra copy step.
FROM node:24-alpine AS frontend
WORKDIR /app
COPY frontend/package.json frontend/package-lock.json ./frontend/
RUN --mount=type=cache,target=/root/.npm \
    npm --prefix frontend ci
COPY frontend/ ./frontend/
RUN mkdir -p backend/BabyTabs.Api && npm --prefix frontend run build

# ---- Stage 2: .NET publish ---------------------------------------------------------------
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS backend
WORKDIR /src
COPY backend/ ./backend/
COPY --from=frontend /app/backend/BabyTabs.Api/wwwroot ./backend/BabyTabs.Api/wwwroot
RUN dotnet publish backend/BabyTabs.Api/BabyTabs.Api.csproj -c Release -o /app/publish

# ---- Stage 3: runtime ---------------------------------------------------------------------
FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
COPY --from=backend /app/publish .
ENV PORT=8080
EXPOSE 8080
ENTRYPOINT ["dotnet", "BabyTabs.Api.dll"]
