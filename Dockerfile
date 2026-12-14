FROM ghcr.io/rhanka/base/node-dev:26@sha256:c5040cd55a12d3a71cda6e9cdab192daf9df12f084959d41b5cde687e2fc5b51 AS deps
WORKDIR /app
COPY --chown=65532:65532 package.json package-lock.json ./
COPY --chown=65532:65532 .security ./.security
# Fail the image build on any unallowlisted HIGH/CRITICAL advisory in the
# runtime dependency tree (the part shipped in the final stage).
RUN node .security/audit-gate.mjs --omit=dev
RUN npm ci

FROM deps AS build
WORKDIR /app
COPY --chown=65532:65532 tsconfig.json tsconfig.build.json codegen.yml ./
COPY --chown=65532:65532 scripts ./scripts
COPY --chown=65532:65532 src ./src
COPY --chown=65532:65532 data ./data
# Regenerate the GraphQL SDK from the committed schema/operations — the output
# src/wave/generated/sdk.ts is gitignored, so it must be produced in the build.
RUN npm run codegen
RUN npm run build
RUN npm prune --omit=dev

# Hardened runtime (rhanka/base-images, apko + Wolfi): no shell or package
# manager. The image entrypoint is node, so CMD lists only the script. The pod
# spec forces uid/gid 1000, which owns the data volume.
FROM ghcr.io/rhanka/base/node:26@sha256:f1c4092f4e76e2aabea0e664a63e2f87be4939e8ac9d68e40d420adda87ccaf0 AS runtime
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
