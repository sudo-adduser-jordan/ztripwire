FROM hexpm/elixir:1.19.4-erlang-28.5.0.2-debian-trixie-20260610-slim@sha256:933b634d750555a1a85032acff10c1f9e37d201b3bf94c85566593f735ae8813

ENV MIX_ENV=prod \
    LANG=C.UTF-8

ARG ZTRIPWIRE_DB_BACKEND=sqlite
ENV ZTRIPWIRE_DB_BACKEND=${ZTRIPWIRE_DB_BACKEND}

COPY --from=node:24-trixie-slim@sha256:4d00acb4bcc42c454c4eb801526f7ad7f772ea3bd4fd168c5cc2e384abcbb9d4 /usr/local /usr/local

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
      build-essential \
      ca-certificates \
      curl \
      git \
      libncurses6 \
      libncursesw6 \
      libssl3t64 \
      libstdc++6 \
      tzdata \
    && rm -rf /var/lib/apt/lists/* \
    && arch="$(dpkg --print-architecture)" \
    && case "$arch" in \
         amd64) task_sha=680859dbb4d881a9c72d4d9a8f510825450849af8567deacd7302c01124416fb ;; \
         arm64) task_sha=d7189d439d4a6058e39e1b2acd7c8b27acd4856691b408f23b242e4294e1df5b ;; \
         *) echo "unsupported architecture: $arch" >&2; exit 1 ;; \
       esac \
    && curl --fail --location --silent --show-error \
       --output /tmp/task.tar.gz \
       "https://github.com/go-task/task/releases/download/v3.54.0/task_linux_${arch}.tar.gz" \
    && echo "${task_sha}  /tmp/task.tar.gz" | sha256sum --check --strict - \
    && tar --extract --gzip --file /tmp/task.tar.gz --directory /usr/local/bin task \
    && chmod 0755 /usr/local/bin/task \
    && rm /tmp/task.tar.gz

WORKDIR /app

RUN mix local.hex --force \
    && mix local.rebar --force

COPY mix.exs mix.lock ./
RUN mix deps.get --only prod

COPY config ./config
RUN mix deps.compile

RUN mix tailwind.install --if-missing \
    && mix esbuild.install --if-missing

COPY assets/package.json assets/package-lock.json ./assets/
WORKDIR /app/assets
RUN npm ci
WORKDIR /app

COPY lib ./lib
COPY assets/js ./assets/js
COPY assets/css ./assets/css
COPY assets/vendor ./assets/vendor
COPY priv/data ./priv/data
COPY priv/gettext ./priv/gettext
COPY priv/repo ./priv/repo
COPY priv/static ./priv/static
COPY Taskfile.yml ./Taskfile.yml

RUN rm -rf priv/static/assets priv/static/cache_manifest.json

RUN mix compile

ENV ZTRIPWIRE_DB_BACKEND=""

ARG SDE_BUILD=3754864
ARG SDE_SHA256=8f0a1e2f486aa064718bc3a912af91dbd0f4734c322f3c246a8193dd2fd2d7ef
ARG COMMIT_HASH=unknown
ENV COMMIT_HASH=${COMMIT_HASH}
RUN mkdir -p priv/sde \
    && curl --fail --location --silent --show-error \
       --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 900 \
       --output /tmp/sde.zip \
       "https://developers.eveonline.com/static-data/tranquility/eve-online-static-data-${SDE_BUILD}-jsonl.zip" \
    && echo "${SDE_SHA256}  /tmp/sde.zip" | sha256sum --check --strict - \
    && mv /tmp/sde.zip priv/sde/eve-online-static-data-latest-jsonl.zip \
    && mix ztripwire.extract_sde

RUN mix tailwind ztripwire --minify \
    && mix esbuild ztripwire --minify \
    && mix phx.digest

RUN mkdir -p /app/logs/test /app/logs/errors /app/priv/db /app/priv/secrets \
    && chown -R 10001:10001 /app \
    && apt-get purge -y --auto-remove build-essential \
    && rm -rf /var/lib/apt/lists/*

ENV HOME=/app

VOLUME ["/app/priv/db", "/app/priv/secrets"]

EXPOSE 4000

USER 10001:10001

HEALTHCHECK --interval=30s --timeout=5s --start-period=180s --retries=3 \
  CMD curl -fsSL -o /dev/null "http://127.0.0.1:4000/health" || exit 1

ENTRYPOINT ["task"]
CMD ["docker:serve"]
