#!/usr/bin/env bash
set -euo pipefail

directory="$(mktemp -d)"
trap 'rm -rf -- "$directory"' EXIT
upstream="$directory/upstream"
dependencies="$directory/dependencies"

prepare_upstream() (
	local name="$1" url="$2"
	local destination="$upstream/$name"
	local cache="node_modules/.cache/observability/upstream/${url#https://codeload.github.com/}"
	local archive checksum staging
	mkdir -p "$destination" "$cache"
	for archive in "$cache/"*.tar.gz; do
		if [[ -f "$archive" ]] && checksum="$(shasum -a 256 <"$archive")" &&
			[[ "${archive##*/}" == "${checksum%% *}.tar.gz" ]]; then
			if tar -xzf "$archive" -C "$destination" --strip-components=1; then
				exit 0
			fi
			rm -rf -- "$destination"
			mkdir -p "$destination"
		fi
	done

	staging="$(mktemp "$cache/.download.XXXXXX")"
	trap 'rm -f -- "$staging"' EXIT
	curl --fail --silent --show-error --location --output "$staging" "$url"
	tar -xzf "$staging" -C "$destination" --strip-components=1
	checksum="$(shasum -a 256 <"$staging")"
	mv -f "$staging" "$cache/${checksum%% *}.tar.gz"
)

install_dependencies() (
	local source="$1" destination="$2" cache="$3"
	local archive="" cache_key staging
	mkdir -p "$destination"
	cp "$source/jsonnetfile.json" "$source/jsonnetfile.lock.json" "$destination/"
	if [[ -n "$cache" && -d "$cache" ]]; then
		cp -R "$cache" "$destination/vendor"
	elif [[ -z "$cache" ]]; then
		cache_key="$(git hash-object "$source/jsonnetfile.json" "$source/jsonnetfile.lock.json")"
		archive="node_modules/.cache/observability/jsonnet/${destination##*/}-${cache_key//$'\n'/-}.tar"
		if [[ -f "$archive" ]] && ! tar -xf "$archive" -C "$destination"; then
			rm -rf -- "$destination/vendor"
		fi
	fi
	(
		cd "$destination"
		"$directory/jb" install
	)
	if ! cmp "$source/jsonnetfile.lock.json" "$destination/jsonnetfile.lock.json"; then
		printf 'Jsonnet dependencies changed from the lockfile in %s.\n' "${source##*/}" >&2
		exit 1
	fi
	if [[ -n "$cache" && ! -d "$cache" ]]; then
		cp -R "$destination/vendor" "$cache"
	elif [[ -n "$archive" ]]; then
		mkdir -p "${archive%/*}"
		staging="$(mktemp "$archive.XXXXXX")"
		trap 'rm -f -- "$staging"' EXIT
		tar -cf "$staging" -C "$destination" vendor
		mv -f "$staging" "$archive"
	fi
)

prepare_upstream kubernetes-mixin \
	https://codeload.github.com/kubernetes-sigs/kubernetes-mixin/tar.gz/refs/tags/version-1.5.6
prepare_upstream node-exporter \
	https://codeload.github.com/prometheus/node_exporter/tar.gz/refs/tags/v1.13.1
prepare_upstream grafana-jsonnet-libs \
	https://codeload.github.com/grafana/jsonnet-libs/tar.gz/59b6c850610f7fa8816851c981bc76b92a55cde9
prepare_upstream dnation-kubernetes-monitoring \
	https://codeload.github.com/dNationCloud/kubernetes-monitoring/tar.gz/refs/tags/v3.0.0
prepare_upstream coredns-mixin \
	https://codeload.github.com/povilasv/coredns-mixin/tar.gz/eb356cfbdcb901fa1a3c3d008faa2a5773a917a1
if ! cmp "$upstream/kubernetes-mixin/jsonnetfile.json" "$upstream/node-exporter/docs/node-mixin/jsonnetfile.json"; then
	printf '%s\n' 'Node Exporter mixin dependencies differ from the locked Kubernetes mixin manifest.' >&2
	exit 1
fi
go build -o "$directory/jb" github.com/jsonnet-bundler/jsonnet-bundler/cmd/jb
install_dependencies "$upstream/kubernetes-mixin" "$dependencies/shared" "${JSONNET_VENDOR_CACHE:-}"
install_dependencies mixins/istio-dependencies "$dependencies/istio" "${ISTIO_JSONNET_VENDOR_CACHE:-}"
install_dependencies mixins/nginx-vts-dependencies "$dependencies/nginx-vts" "${NGINX_VTS_JSONNET_VENDOR_CACHE:-}"
install_dependencies mixins/apache-http-coredns-dependencies "$dependencies/apache-http-coredns" "${APACHE_HTTP_COREDNS_JSONNET_VENDOR_CACHE:-}"

GOGC="${GOGC:-200}" go tool jsonnet -J "$upstream" -J "$upstream/grafana-jsonnet-libs" \
	-J "$dependencies/istio/vendor" -J "$dependencies/shared/vendor" \
	-J "$dependencies/apache-http-coredns/vendor" \
	-S -c -m "$OUTPUT_DIR" mixins/main.jsonnet
go tool jsonnet -J "$upstream" -J "$dependencies/nginx-vts/vendor" \
	-S -c -m "$OUTPUT_DIR" mixins/nginx-vts.libsonnet
CGO_ENABLED=0 go run ./cmd/formatyaml -strip-promql-comments "$OUTPUT_DIR"/*.yaml
pnpm fix:ultracite --no-error-on-unmatched-pattern "$OUTPUT_DIR"
