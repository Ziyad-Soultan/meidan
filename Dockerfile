ARG ELIXIR_IMAGE=elixir:1.19-slim@sha256:b0082436839969c6eac09ee99515980322d8ecadd302ff7b9fd6547aa24cddf9
FROM ${ELIXIR_IMAGE} AS build
ENV MIX_ENV=prod ERL_FLAGS="+S 4:4" MIX_HOME=/opt/mix HEX_HOME=/opt/hex
RUN apt-get update && apt-get install -y --no-install-recommends git build-essential ca-certificates && rm -rf /var/lib/apt/lists/* \
    && mix local.hex --force && mix local.rebar --force
WORKDIR /app
COPY mix.exs mix.lock ./
COPY config config
RUN mix deps.get --only prod && mix deps.compile
COPY lib lib
COPY priv priv
COPY assets assets
RUN mix compile --warnings-as-errors && mix assets.deploy && mix release

FROM ${ELIXIR_IMAGE} AS runtime
RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates curl && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 1000 meidan && useradd --uid 1000 --gid 1000 --create-home meidan \
    && install -d -o meidan -g meidan /var/lib/meidan /var/lib/meidan/tmp
WORKDIR /app
COPY --from=build --chown=meidan:meidan /app/_build/prod/rel/meidan ./
COPY --chmod=755 docker/entrypoint.sh /app/entrypoint.sh
ENV PHX_SERVER=true MEIDAN_BIND_ALL=1 MEIDAN_DATA_DIR=/var/lib/meidan TMPDIR=/var/lib/meidan/tmp ERL_FLAGS="+S 4:4"
USER meidan
EXPOSE 4000
ENTRYPOINT ["/app/entrypoint.sh"]
