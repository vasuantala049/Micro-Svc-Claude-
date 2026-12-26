#!/usr/bin/env bash
# Runs the unit tests of one service in its own toolchain image. Usage: test.sh <service>
. "$(dirname "$0")/lib.sh"
service=$1
image=$(builder_image "$service")

# The source is mounted read-only, so tests cannot leave files behind in the workspace.
case $service in
  frontend | checkoutservice | productcatalogservice | shippingservice)
    docker run --rm -v "$ROOT/src/$service:/src:ro" -w /src \
      -v boutique-go-mod:/go/pkg/mod -v boutique-go-build:/root/.cache/go-build \
      "$image" go test ./...
    ;;
  cartservice)
    docker run --rm -v "$ROOT/src/cartservice:/in:ro" -v boutique-nuget:/root/.nuget/packages \
      "$image" sh -c 'cp -r /in /work && cd /work/tests && dotnet test'
    ;;
  *)
    echo "$service has no automated tests"
    ;;
esac
