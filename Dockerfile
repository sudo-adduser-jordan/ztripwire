FROM hexpm/elixir:1.19.4-erlang-28.5.0.2-debian-trixie-20260610-slim@sha256:933b634d750555a1a85032acff10c1f9e37d201b3bf94c85566593f735ae8813

ENV MIX_ENV=prod \
    LANG=C.UTF-8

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
    && curl --fail --location --silent --show-error \
       --output /tmp/task.tar.gz \
       "https://github.com/go-task/task/releases/download/v3.54.0/task_linux_${arch}.tar.gz" \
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
COPY web ./web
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

RUN mkdir -p priv/sde \
    && curl --fail --location --silent --show-error \
       --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 900 \
       --output priv/sde/eve-online-static-data-latest-jsonl.zip \
       https://developers.eveonline.com/static-data/eve-online-static-data-latest-jsonl.zip

RUN mix tailwind ztripwire --minify \
    && mix esbuild ztripwire --minify \
    && mix phx.digest

RUN mkdir -p /app/logs/test /app/logs/errors /data \
    && chown -R 10001:10001 /app /data \
    && apt-get purge -y --auto-remove build-essential \
    && rm -rf /var/lib/apt/lists/*

ENV HOME=/app \
    PHX_SERVER=true \
    DATABASE_PATH=/data/ztripwire-prod.db

VOLUME ["/data"]

EXPOSE 4000

USER 10001:10001

HEALTHCHECK --interval=30s --timeout=5s --start-period=180s --retries=3 \
  CMD curl -fsS -o /dev/null "http://127.0.0.1:${PORT:-4000}/" || exit 1

ENTRYPOINT ["task"]
CMD ["docker:serve"]
