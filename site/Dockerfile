# The public site of conductor.dendral.net (conductor#375): nginx with static files only. Build it from the repo root:
#
#   docker build -f site/Dockerfile -t conductor-site .
#   docker run --rm -p 8080:80 conductor-site      # then open http://localhost:8080
#
# The first stage runs `mix site.build`, which renders the landing page from the app's template and writes the Docs.
# It runs in prod, so the page holds none of the debug attributes of dev, such as `data-phx-loc`, and it reads no
# secret, as the task reads no runtime config (test/mix/tasks/site.build_test.exs). The image that serves the site
# holds only nginx, its config and the built folder (test/architecture/site_static_only_test.exs).

ARG ELIXIR_VERSION=1.20.4
ARG OTP_VERSION=27.3.4.17
ARG DEBIAN_VERSION=trixie-20260918-slim

FROM docker.io/hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION} AS builder

RUN apt-get update \
  && apt-get install -y --no-install-recommends build-essential git ca-certificates \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /app
RUN mix local.hex --force && mix local.rebar --force
ENV MIX_ENV="prod"

COPY mix.exs mix.lock ./
RUN mix deps.get
COPY config config
RUN mix deps.compile
RUN mix assets.setup

# The app, its assets, and the Markdown files that the Docs hold.
COPY .env.example ./
COPY lib lib
COPY priv priv
COPY assets assets
COPY storybook storybook
COPY README.md AGENTS.md LICENSE ./
COPY guides guides
RUN mix site.build --output /site

FROM nginx:1.27-alpine
RUN rm -rf /usr/share/nginx/html/* /etc/nginx/conf.d/*
COPY site/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /site/ /usr/share/nginx/html/
EXPOSE 80
