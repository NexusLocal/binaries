#!/bin/bash
#
# Compares the versions in sources.lock with the newest upstream release of the same version
# line, and prints one line for each source that has a newer release:
#
#   scripts/check-updates.sh
#
# It changes nothing. scripts/update-sources.sh reads this list and updates sources.lock after a
# check of each download against the checksum of upstream.
#
# Needs curl and jq. It uses GH_TOKEN for the GitHub API when it is set.

set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$root/scripts/upstream.sh"

report() {
    local name="$1" newest="$2" current
    current="$(pinned "$name")"

    if [ -z "$newest" ] || [ "$newest" = "null" ]; then
        echo "- $name: the newest version could not be read"
        return
    fi

    # A release of an older line can be the newest release of a project. endoflife.date can also be
    # later than a person who updated sources.lock. So an older version is no update.
    if newer "$newest" "$current"; then
        echo "- $name: $current -> $newest"
    elif [ "${NEXUS_SHOW_ALL:-}" = "1" ]; then
        echo "  $name: $current is the newest"
    fi
}

# For a project without releases. Its version in sources.lock is the start of a commit.
report_commit() {
    local name="$1" current newest status
    current="$(pinned "$name")"
    newest="$(github_api "repos/$2/commits/HEAD" | jq -r .sha | cut -c "1-${#current}")"
    status="$(github_api "repos/$2/compare/$current...$newest" | jq -r .status)"

    if [ -z "$newest" ] || [ "$newest" = "null" ] || [ -z "$status" ] || [ "$status" = "null" ]; then
        echo "- $name: the newest version could not be read"
    elif [ "$status" = "ahead" ]; then
        echo "- $name: $current -> $newest"
    elif [ "${NEXUS_SHOW_ALL:-}" = "1" ]; then
        echo "  $name: $current is the newest"
    fi
}

endoflife_latest() {
    read_url --max-time 30 "https://endoflife.date/api/$1.json" | jq -r --arg cycle "$2" '.[] | select(.cycle == $cycle) | .latest'
}

# A PECL source on a stable release follows the stable releases. A source on a test release or on a
# commit follows the rule of follow_next in scripts/upstream.sh. swoole stays in its version line,
# because each new line drops a PHP version. scripts/check-lines.sh reports a new line.
report_pecl() {
    local name="$1" current next
    current="$(pinned "$name")"

    if [ "$name" = "pecl-swoole" ]; then
        report "$name" "$(pecl_line_release swoole "$(pinned_line "$name" 2)")"
        return
    fi

    if ! is_commit_version "$current" && ! is_test_release "$current"; then
        report "$name" "$(pecl_release "$(pecl_name "$name")" stable)"
        return
    fi

    if ! next="$(follow_next "$name")"; then
        echo "- $name: the newest version could not be read"
        return
    fi

    if [ -n "$next" ]; then
        echo "- $name: $current -> $next"
    elif [ "${NEXUS_SHOW_ALL:-}" = "1" ]; then
        echo "  $name: $current is the newest"
    fi
}

node_latest() {
    read_url --max-time 30 https://nodejs.org/dist/index.json | jq -r --arg major "v$1." '[.[] | select(.version | startswith($major))][0].version' | sed 's/^v//'
}

# The newest fmt that cmake/libfmt.cmake of a MariaDB release names. products/mariadb.sh reads
# the same version. The older version in that file is for an old GCC.
mariadb_fmt() {
    read_url --max-time 30 "https://raw.githubusercontent.com/MariaDB/server/mariadb-$1/cmake/libfmt.cmake" |
        grep -oE 'fmtlib/fmt/releases/download/[0-9.]+/' | cut -d/ -f5 | sort -V | tail -1
}

# full.json of MongoDB lists each build of each release and has a size of about 50 MB. So the
# script reads it one time for all lines. Only a production release with a build for macOS on Apple
# silicon counts.
mongodb_releases() {
    read_url --max-time 120 https://downloads.mongodb.org/full.json |
        jq -r '.versions[] | select(.production_release and any(.downloads[]?; .target == "macos" and .arch == "arm64" and .edition == "base")) | .version'
}

for line in 8.2 8.3 8.4 8.5 8.6; do report "php-$line" "$(endoflife_latest php "$line")"; done
for line in 8.0 8.4 9.7; do report "mysql-$line" "$(endoflife_latest mysql "$line")"; done

# The build of MariaDB stops when fmt in sources.lock is not the fmt of the MariaDB release. So
# fmt gets the newest version that the newest release of a MariaDB line names, in the same update
# as MariaDB. When one release could not be read, fmt is not updated.
fmt_named=""
for line in 10.11 11.4 11.8 12.3; do
    newest="$(endoflife_latest mariadb "$line")"
    report "mariadb-$line" "$newest"
    named="$(mariadb_fmt "$newest")"

    if [ -z "$named" ]; then
        fmt_named="unknown"
    elif [ "$fmt_named" != "unknown" ]; then
        fmt_named="$fmt_named $named"
    fi
done
[ "$fmt_named" != "unknown" ] || fmt_named=""
report fmt "$(printf '%s\n' $fmt_named | sort -V | tail -1)"
for line in 14 15 16 17 18 19; do report "postgresql-$line" "$(endoflife_latest postgresql "$line")"; done
report redis-7.2 "$(endoflife_latest redis 7.2)"
report redis-8.2 "$(endoflife_latest redis 8.2)"
report redis-8 "$(github_latest redis/redis "")"
report nginx "$(endoflife_latest nginx "$(pinned nginx | cut -d. -f1-2)")"
report httpd "$(endoflife_latest apache-http-server 2.4)"
report openssl "$(endoflife_latest openssl 3.5)"
for line in 22 24 26; do report "node-$line" "$(node_latest "$line")"; done
mongodb_versions="$(mongodb_releases)"
for line in 7.0 8.0 9.0; do report "mongodb-$line" "$(awk -v line="$line." 'index($0, line) == 1' <<< "$mongodb_versions" | sort -V | tail -1)"; done
report composer "$(read_url --max-time 30 https://getcomposer.org/versions | jq -r '.stable[0].version')"
report mailpit "$(github_latest axllent/mailpit)"
report cloudflared "$(github_latest cloudflare/cloudflared "")"
for line in 2 3; do report "wp-cli-$line" "$(github_line_tag wp-cli/wp-cli "v$line.")"; done
report wordpress "$(read_url --max-time 30 https://api.wordpress.org/core/version-check/1.7/ | jq -r '.offers[0].version')"
report sqlite-database-integration "$(read_url --max-time 30 https://api.wordpress.org/plugins/info/1.0/sqlite-database-integration.json | jq -r .version)"

report pcre2 "$(github_latest PCRE2Project/pcre2 pcre2-)"
report zlib "$(github_latest madler/zlib)"
report brotli "$(github_latest google/brotli)"
report nghttp2 "$(github_latest nghttp2/nghttp2)"
report libmaxminddb "$(github_latest maxmind/libmaxminddb "")"
report geoip2 "$(github_latest leev/ngx_http_geoip2_module "")"
report njs "$(github_latest nginx/njs "")"
report pgvector "$(github_latest_tag pgvector/pgvector)"
report libsodium "$(github_latest jedisct1/libsodium "" | sed 's/-RELEASE$//')"
report libzip "$(github_latest nih-at/libzip)"
report libjpeg-turbo "$(github_latest libjpeg-turbo/libjpeg-turbo "")"
report oniguruma "$(github_latest kkos/oniguruma)"
report libyaml "$(github_latest yaml/libyaml "")"
report libmemcached "$(github_latest awesomized/libmemcached "")"
report unixodbc "$(github_latest lurcher/unixODBC)"
report tidy-html5 "$(github_latest htacg/tidy-html5 "")"
report imagemagick "$(github_latest ImageMagick/ImageMagick "")"
# These sources stay in their version line. scripts/check-lines.sh reports a new line. A new major
# version of ICU also changes the sort order of the PostgreSQL databases of the users.
report icu "$(github_line_tag unicode-org/icu "release-$(pinned_line icu 1)." release-)"
report libpng "$(github_line_tag pnggroup/libpng "v$(pinned_line libpng 2).")"
report libwebp "$(github_line_tag webmproject/libwebp "v$(pinned_line libwebp 1).")"
report freetype "$(listed_latest https://download.savannah.gnu.org/releases/freetype/ freetype "$(pinned_line freetype 1)")"
report gettext "$(listed_latest https://ftp.gnu.org/gnu/gettext/ gettext "$(pinned_line gettext 1)")"
report openldap "$(listed_latest https://www.openldap.org/software/download/OpenLDAP/openldap-release/ openldap "$(pinned_line openldap 2)")"
report postgis "$(listed_latest https://download.osgeo.org/postgis/source/ postgis "$(pinned_line postgis 2)")"
# pgrouting-4.0 has no report. pgRouting 4.1 can only update a database with a 4.0 that is older than
# itself, and the package has that library only for such a database.
report pgrouting "$(github_line_tag pgRouting/pgrouting "v$(pinned_line pgrouting 2).")"
report geos "$(listed_latest https://download.osgeo.org/geos/ geos "$(pinned_line geos 1)")"
report proj "$(github_line_tag OSGeo/PROJ "$(pinned_line proj 1)." "")"
report json-c "$(json_c_latest | awk -v line="$(pinned_line json-c 1)." 'index($0, line) == 1' | tail -1)"
report protobuf-c "$(github_line_tag protobuf-c/protobuf-c "v$(pinned_line protobuf-c 2).")"
report apr "$(listed_latest https://archive.apache.org/dist/apr/ apr "$(pinned_line apr 2)")"
report apr-util "$(listed_latest https://archive.apache.org/dist/apr/ apr-util "$(pinned_line apr-util 2)")"
report headers-more "$(github_line_tag openresty/headers-more-nginx-module "v$(pinned_line headers-more 1).")"
# A new line of msphpsql can drop a PHP version, as 5.14 dropped PHP 8.2 and 8.3.
report msphpsql "$(github_line_tag microsoft/msphpsql "v$(pinned_line msphpsql 2).")"
report msphpsql-5.13 "$(github_line_tag microsoft/msphpsql v5.13.)"
report mongodb-tools "$(mongodb_tools_latest "$(pinned_line mongodb-tools 1)")"
report_commit ngx_brotli google/ngx_brotli
report pkgconf "$(listed_latest https://distfiles.ariadne.space/pkgconf/ pkgconf "$(pinned_line pkgconf 1)")"
report m4 "$(listed_latest https://ftp.gnu.org/gnu/m4/ m4 "$(pinned_line m4 1)")"
report autoconf "$(listed_latest https://ftp.gnu.org/gnu/autoconf/ autoconf "$(pinned_line autoconf 1)")"
report cmake "$(github_latest Kitware/CMake)"
report ninja "$(github_latest ninja-build/ninja)"
report go "$(read_url --max-time 30 'https://go.dev/dl/?mode=json' | jq -r '.[0].version' | sed 's/^go//')"
for name in $(awk '$1 ~ /^pecl-/ { print $1 }' "$root/sources.lock"); do report_pecl "$name"; done

# The last day of security fixes in support.lock, against endoflife.date. The LTS flags are not
# compared: endoflife.date gives a date for some of them, and the decision record sets them.
# A line newer than each line that endoflife.date lists is unlisted.
endoflife_end() {
    read_url --max-time 30 "https://endoflife.date/api/$1.json" | jq -r --arg cycle "$2" '
        def numbers: split(".") | map(tonumber? // 0);
        (map(select(.cycle == $cycle))[0]) as $match
        | if $match != null then (if $match.eol == false then "-" else $match.eol end)
          elif ($cycle | numbers) > (map(.cycle | numbers) | max) then "unlisted"
          else empty end'
}

report_support() {
    local name="$1" line="$2" newest="$3" current
    current="$(awk -v name="$name" -v line="$line" '$1 == name && $2 == line { print $4 }' "$root/support.lock")"

    # endoflife.date can list a new line some days later. Until then the date in support.lock stays.
    if [ "$newest" = "unlisted" ]; then
        [ "${NEXUS_SHOW_ALL:-}" != "1" ] || echo "  support of $name $line: endoflife.date does not list this version yet"
        return
    fi

    if [ -z "$newest" ] || [ "$newest" = "null" ]; then
        echo "- support of $name $line: the end of security fixes could not be read"
        return
    fi

    if [ "$current" != "$newest" ]; then
        echo "- support of $name $line: security fixes end on ${current:-nothing} -> $newest"
    fi
}

for line in 8.2 8.3 8.4 8.5 8.6; do report_support php "$line" "$(endoflife_end php "$line")"; done
for line in 8.0 8.4 9.7; do report_support mysql "$line" "$(endoflife_end mysql "$line")"; done
for line in 10.11 11.4 11.8 12.3; do report_support mariadb "$line" "$(endoflife_end mariadb "$line")"; done
for line in 14 15 16 17 18 19; do report_support postgresql "$line" "$(endoflife_end postgresql "$line")"; done
report_support redis 7.2 "$(endoflife_end redis 7.2)"
report_support redis 8.2 "$(endoflife_end redis 8.2)"
report_support redis 8 "$(endoflife_end redis "$(pinned_line redis-8 2)")"
report_support nginx "$(pinned_line nginx 2)" "$(endoflife_end nginx "$(pinned_line nginx 2)")"
report_support httpd 2.4 "$(endoflife_end apache-http-server 2.4)"
for line in 22 24 26; do report_support node "$line" "$(endoflife_end nodejs "$line")"; done
for line in 7.0 8.0 9.0; do report_support mongodb "$line" "$(endoflife_end mongodb "$line")"; done
