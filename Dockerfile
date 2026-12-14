FROM node:24-bookworm-slim AS deps
WORKDIR /app
COPY package.json package-lock.json ./
COPY .security ./.security
# Fail the image build on any unallowlisted HIGH/CRITICAL advisory in the
# runtime dependency tree (the part shipped in the final stage).
RUN node .security/audit-gate.mjs --omit=dev
RUN npm ci

FROM deps AS build
WORKDIR /app
COPY tsconfig.json tsconfig.build.json codegen.yml ./
COPY scripts ./scripts
COPY src ./src
COPY data ./data
# Regenerate the GraphQL SDK from the committed schema/operations — the output
# src/wave/generated/sdk.ts is gitignored, so it must be produced in the build.
RUN npm run codegen
RUN npm run build
RUN npm prune --omit=dev

# Distroless runtime: no shell or package manager. The image entrypoint is
# node, so CMD lists only the script. The pod spec forces uid/gid 1000.
FROM gcr.io/distroless/nodejs24-debian12:nonroot AS runtime
ENV NODE_ENV=production
ENV PORT=8080
WORKDIR /app
COPY --from=build --chown=1000:1000 /app/package.json /app/package-lock.json ./
COPY --from=build --chown=1000:1000 /app/node_modules ./node_modules
COPY --from=build --chown=1000:1000 /app/dist ./dist
COPY --from=build --chown=1000:1000 /app/data ./data
USER 1000:1000
EXPOSE 8080
CMD ["dist/entrypoints/oauth-http.js"]
