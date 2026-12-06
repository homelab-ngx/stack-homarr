{ config, lib, pkgs, ... }:

# Homarr under podman inside the stack (the containers grant), from its
# published image. Inside the container one script runs nginx on 7575, the
# Next.js server behind it, and a Redis of its own.
#
# Its state is in /var/lib/homarr, the container's /appdata:
#   db/db.sqlite           boards, apps, integrations, users and settings;
#                          the integrations' passwords and API keys are
#                          encrypted with SECRET_ENCRYPTION_KEY
#   trusted-certificates/  certificates added under Settings
#   redis/                 Redis's dump: caches and queues, made again
#
# The encryption key comes from its variable, or is made at the first start
# and kept in /var/lib/homarr-secrets, which only root reads.

let
  dataDir = "/var/lib/homarr";
  secretsDir = "/var/lib/homarr-secrets";
  dumpDir = "/var/backup/homarr";
  envFile = "/run/homarr/env";
  port = 7575;

  # Homarr's settings, written as root before each start into the unit's
  # runtime folder, which systemd removes on stop:
  #
  # - SECRET_ENCRYPTION_KEY: the variable, else the kept key.
  # - OIDC sign-in when OIDC_ISSUER_URL, OIDC_CLIENT_ID and
  #   OIDC_CLIENT_SECRET are all set. Homarr's own accounts stay on beside
  #   it. It reads the user from the userinfo endpoint, which every provider
  #   serves, since some put only `sub` in the ID token.
  writeEnv = pkgs.writeShellScript "homarr-env" ''
    set -eu
    umask 077
    value() { if [ -s "/run/secrets/$1" ]; then cat "/run/secrets/$1"; fi; }

    key=$(value SECRET_ENCRYPTION_KEY)
    if [ -z "$key" ]; then
      install -d -m 0700 ${secretsDir}
      if [ ! -s ${secretsDir}/SECRET_ENCRYPTION_KEY ]; then
        ${pkgs.openssl}/bin/openssl rand -hex 32 | tr -d '\n' > ${secretsDir}/SECRET_ENCRYPTION_KEY.new
        mv ${secretsDir}/SECRET_ENCRYPTION_KEY.new ${secretsDir}/SECRET_ENCRYPTION_KEY
      fi
      key=$(cat ${secretsDir}/SECRET_ENCRYPTION_KEY)
    fi
    if ! printf '%s' "$key" | grep -Eqx '[0-9a-fA-F]{64}'; then
      echo "SECRET_ENCRYPTION_KEY must be 64 hex characters, such as the output of: openssl rand -hex 32" >&2
      exit 1
    fi

    issuer=$(value OIDC_ISSUER_URL)
    client=$(value OIDC_CLIENT_ID)
    secret=$(value OIDC_CLIENT_SECRET)

    {
      echo "SECRET_ENCRYPTION_KEY=$key"
      if [ -n "$issuer" ] && [ -n "$client" ] && [ -n "$secret" ]; then
        echo "AUTH_PROVIDERS=credentials,oidc"
        echo "AUTH_OIDC_ISSUER=$issuer"
        echo "AUTH_OIDC_CLIENT_ID=$client"
        echo "AUTH_OIDC_CLIENT_SECRET=$secret"
        echo "AUTH_OIDC_FORCE_USERINFO=true"
      else
        echo "AUTH_PROVIDERS=credentials"
        if [ -n "$issuer$client$secret" ]; then
          echo "OIDC sign-in is off: it needs OIDC_ISSUER_URL, OIDC_CLIENT_ID and OIDC_CLIENT_SECRET" >&2
        fi
      fi
    } > ${envFile}.new
    mv ${envFile}.new ${envFile}
  '';

  # A copy of the database, made with SQLite's backup API, so a backup never
  # holds it caught halfway through a write.
  dumpDb = pkgs.writeShellScript "homarr-dump" ''
    set -eu
    install -d -m 0700 ${dumpDir}
    db=${dataDir}/db/db.sqlite
    if [ ! -f "$db" ]; then
      echo "no database yet"
      exit 0
    fi
    rm -f ${dumpDir}/db.sqlite.new
    ${pkgs.sqlite}/bin/sqlite3 "$db" ".backup '${dumpDir}/db.sqlite.new'"
    mv ${dumpDir}/db.sqlite.new ${dumpDir}/db.sqlite
  '';
in
{
  virtualisation.podman.enable = true;
  virtualisation.oci-containers.backend = "podman";

  systemd.tmpfiles.rules = [ "d ${dataDir} 0750 root root -" ];

  systemd.services.podman-homarr.serviceConfig = {
    RuntimeDirectory = "homarr";
    ExecStartPre = lib.mkBefore [ "${writeEnv}" ];
  };

  virtualisation.oci-containers.containers.homarr = {
    # v2.16.0
    image = "ghcr.io/homarr-labs/homarr@sha256:8f697d0d94c04170708d2ea0aa42420ace43ad741639dcb325e232bc1c8bcabc";
    ports = [ "${toString port}:7575" ];
    volumes = [ "${dataDir}:/appdata" ];
    environment = {
      TZ = if config.time.timeZone != null then config.time.timeZone else "UTC";
      # There is no Docker or Podman socket for Homarr to read.
      ENABLE_DOCKER = "false";
    };
    environmentFiles = [ envFile ];
  };

  environment.systemPackages = [ pkgs.sqlite ];

  systemd.services.homarr-dump = {
    description = "Copy Homarr's database for a backup";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = dumpDb;
    };
  };
}
