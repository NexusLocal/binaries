# The compiled-in prefix is a folder that only root can create, so a PHP that runs without -c
# can never load a php.ini that another user put there. Nexus always passes the php.ini and the
# extension folder itself.
PHP_PREFIX=/var/empty/nexus/php

# There is no libargon2. libsodium and libargon2 both export blake2b_init, blake2b_update and
# blake2b_final, so in a static link argon2 called the libsodium versions with a smaller struct
# and overflowed its stack. ext/sodium provides PASSWORD_ARGON2I and PASSWORD_ARGON2ID itself.
PHP_LIBRARIES="openssl icu oniguruma libsodium libzip libpng libjpeg-turbo libwebp freetype gettext libyaml gmp libmemcached openldap postgresql-18 imagemagick unixodbc tidy-html5"
PHP_EXTENSIONS="igbinary redis xdebug pcov apcu yaml imagick mailparse memcached mongodb"

# Revision 2 added mailparse. Revision 3 added the license of each program in the package.
# Revision 4 added the licenses of the libraries in the source of PHP. Revision 5 adds gmp and
# memcached. Revision 6 adds mongodb. Revision 7 gives Imagick from git its version number.
# Revision 8 puts the libraries of ImageMagick into the Imagick extension of PHP 8.5 and older.
# Revision 9 adds sqlsrv, pdo_sqlsrv and tidy. Revision 10 adds swoole.
PHP_REVISION=10

# The license files of the programs in the package besides PHP and igbinary. Each line gives the
# name in licenses/, the source in sources.lock and the file in that source. The extensions,
# OpenSSL, ICU, libintl, GMP, libpq and the static libraries are all in the package. So their
# licenses go with it. FreeType offers two licenses. The package uses the FreeType License (FTL).
# The BDF and PCF drivers of FreeType have their own license in their README. The text of the
# LGPL 3 of GMP adds to the text of the GPL 3. FastLZ is in the source of memcached. The LICENSE of
# mongodb is also that of libbson, libmongoc and kms-message in its source. unixODBC contains libltdl,
# which has the LGPL with an exception of its own. msphpsql is the source of sqlsrv and pdo_sqlsrv.
PHP_LICENSES="
openssl openssl LICENSE.txt
icu icu LICENSE
libintl gettext gettext-runtime/intl/COPYING.LIB
oniguruma oniguruma COPYING
libsodium libsodium LICENSE
libzip libzip LICENSE
libpng libpng LICENSE
libjpeg-turbo libjpeg-turbo LICENSE.md
libjpeg-turbo-ijg libjpeg-turbo README.ijg
libwebp libwebp COPYING
freetype freetype LICENSE.TXT
freetype-ftl freetype docs/FTL.TXT
freetype-bdf freetype src/bdf/README
freetype-pcf freetype src/pcf/README
libyaml libyaml License
gmp gmp COPYING.LESSERv3
gmp-gpl gmp COPYINGv3
libmemcached libmemcached LICENSE
openldap openldap LICENSE
openldap-copyright openldap COPYRIGHT
libpq postgresql-18 COPYRIGHT
imagemagick imagemagick LICENSE
imagemagick-notice imagemagick NOTICE
unixodbc unixodbc COPYING
unixodbc-libltdl unixodbc libltdl/COPYING.LIB
tidy-html5 tidy-html5 README/LICENSE.md
msphpsql msphpsql LICENSE
redis pecl-redis LICENSE
xdebug pecl-xdebug LICENSE
pcov pecl-pcov LICENSE
apcu pecl-apcu LICENSE
apcu-notice pecl-apcu NOTICE
yaml pecl-yaml LICENSE
imagick pecl-imagick LICENSE
mailparse pecl-mailparse LICENSE
memcached pecl-memcached LICENSE
fastlz pecl-memcached fastlz/LICENSE
mongodb pecl-mongodb LICENSE
mongodb-third-party pecl-mongodb THIRD_PARTY_NOTICES
"

# The PECL extensions of one PHP version. swoole 6.3 refuses PHP 8.6, and swoole 6.4 will support it.
php_extensions() {
    case "$1" in
        8.2|8.3|8.4|8.5) echo "$PHP_EXTENSIONS swoole" ;;
        *) echo "$PHP_EXTENSIONS" ;;
    esac
}

# The source of an extension for one PHP version. A line pecl-<name>-php<version>, for example
# pecl-xdebug-php86, is for an extension whose releases do not support that PHP version yet. It
# follows a test release or git until a release does (scripts/check-updates.sh). The other PHP
# versions use pecl-<name>.
php_source() {
    local own="pecl-$2-php${1//./}"

    if source_field "$own" 1 > /dev/null; then
        echo "$own"
        return
    fi

    echo "pecl-$2"
}

# The folder of an unpacked extension source.
php_source_dir() {
    local source_name
    source_name="$(php_source "$1" "$2")"
    echo "$WORK_DIR/$source_name-$(source_version "$source_name")"
}

# The source of sqlsrv and pdo_sqlsrv. Version 5.14 refuses PHP 8.2 and 8.3.
msphpsql_source() {
    case "$1" in
        8.2|8.3) echo "msphpsql-5.13" ;;
        *) echo "msphpsql" ;;
    esac
}

add_php_licenses() {
    local package="$1" src="$2" minor="$3" name source_name file dir

    add_license "$package" php "$src/LICENSE"

    while read -r name source_name file; do
        [ -n "$name" ] || continue
        [ "$source_name" != "msphpsql" ] || source_name="$(msphpsql_source "$minor")"

        case "$source_name" in
            pecl-*) dir="$(php_source_dir "$minor" "${source_name#pecl-}")" ;;
            *) dir="$WORK_DIR/$source_name-$(source_version "$source_name")" ;;
        esac

        add_license "$package" "$name" "$dir/$file"
    done <<< "$PHP_LICENSES"

    add_license "$package" igbinary "$(php_source_dir "$minor" igbinary)/COPYING"

    # libmemcached 1.0.18 had this notice in md5.cc. Later versions have the same code without it.
    add_license "$package" libmemcached-md5 "$NEXUS_REPO/licenses/libmemcached-md5.txt"

    add_license_from_comment "$package" memcached-g-fmt \
        "$(php_source_dir "$minor" memcached)/g_fmt.c" "Permission to use"

    add_mongodb_notices "$package" "$minor"
    add_php_source_licenses "$package" "$src" "$minor"

    if [[ " $(php_extensions "$minor") " == *" swoole "* ]]; then
        add_swoole_licenses "$package" "$minor"
    fi
}

# swoole has code of PHP, llhttp, nghttp2, nlohmann/json and Boost in its source. The Boost license is
# not in this source. So that text comes from Boost. The author of the multipart parser is only in a
# comment.
add_swoole_licenses() {
    local package="$1" src
    src="$(php_source_dir "$2" swoole)"

    add_license "$package" swoole "$src/LICENSE"
    add_license "$package" swoole-php "$src/thirdparty/php/LICENSE"
    add_license "$package" swoole-llhttp "$src/thirdparty/llhttp/LICENSE-MIT"
    add_license "$package" swoole-nghttp2 "$src/thirdparty/nghttp2/COPYING"
    add_license "$package" swoole-nlohmann "$src/thirdparty/nlohmann/LICENSE.MIT"
    add_license "$package" swoole-boost "$NEXUS_REPO/licenses/boost.txt"

    (
        cd "$src"
        find src include ext-src thirdparty -type f \( -name '*.c' -o -name '*.cc' -o -name '*.h' -o -name '*.hpp' -o -name '*.S' \) |
            grep -v -E '^thirdparty/(hiredis|pdo_|php8|php/ssh2)|php_swoole_(firebird|odbc|oracle|pgsql|sqlite|ssh2|ftp)'
    ) | add_source_notices "$package" swoole-source-notices "$src"
}

# libbson and libmongoc have code of other authors, such as utf8proc and uthash, with its license
# only in a comment. The source of jsonsl names a LICENSE file that is not in this source. So that
# text comes from the project of jsonsl. The libraries zlib and libmongocrypt of this source are not
# built, and the files for Windows are empty on macOS.
add_mongodb_notices() {
    local package="$1" src
    src="$(php_source_dir "$2" mongodb)"

    add_license "$package" jsonsl "$NEXUS_REPO/licenses/jsonsl.txt"

    (
        cd "$src"
        find . -type f \( -name '*.c' -o -name '*.h' \) | sed 's|^\./||' |
            grep -v -E '^(tests|src/libmongocrypt[^/]*|src/libmongoc/src/zlib-[^/]*)/|(secure-channel|cng|sspi|windows)'
    ) | add_source_notices "$package" mongodb-source-notices "$src" "permission under its copyrights"
}

# The libraries in the source of PHP that the package contains. PCRE2, libgd and xxHash have their
# license only in a comment. DynASM, the assembler of the JIT, has it in a string in dynasm.lua.
# libudis86 is only for the JIT on Intel, and oci8 is not built. So their licenses stay out.
add_php_source_licenses() {
    local package="$1" src="$2" minor="$3" ir="$2/ext/opcache/jit/ir" dynasm

    # From PHP 8.6 on, the LICENSE of PHP also covers the Zend Engine.
    case "$minor" in
        8.2|8.3|8.4|8.5) add_license "$package" zend "$src/Zend/LICENSE" ;;
    esac

    add_license "$package" zend-asm "$src/Zend/asm/LICENSE"
    add_license "$package" tsrm "$src/TSRM/LICENSE"
    add_license "$package" php-fpm "$src/sapi/fpm/LICENSE"
    add_license "$package" libbcmath "$src/ext/bcmath/libbcmath/LICENSE"
    add_license "$package" timelib "$src/ext/date/lib/LICENSE.rst"
    add_license "$package" libmagic "$src/ext/fileinfo/libmagic/LICENSE"
    add_license "$package" libmbfl "$src/ext/mbstring/libmbfl/LICENSE"
    add_license "$package" libavifinfo "$src/ext/standard/libavifinfo/LICENSE"
    add_license_from_comment "$package" pcre2 "$src/ext/pcre/pcre2lib/pcre2.h" "Redistribution and use"
    add_license_from_comment "$package" libgd "$src/ext/gd/libgd/gd.h" "Permission to use"
    add_license_from_comment "$package" xxhash "$src/ext/hash/xxhash/xxhash.h" "Redistribution and use"

    case "$minor" in
        8.2|8.3)
            dynasm="$src/ext/opcache/jit/dynasm/dynasm.lua"
            ;;
        8.4)
            dynasm="$ir/dynasm/dynasm.lua"
            add_license "$package" opcache-jit-ir "$ir/LICENSE"
            add_license "$package" lexbor "$src/ext/dom/lexbor/LICENSE"
            add_license "$package" lexbor-notice "$src/ext/dom/lexbor/NOTICE"
            ;;
        *)
            dynasm="$ir/dynasm/dynasm.lua"
            add_license "$package" opcache-jit-ir "$ir/LICENSE"
            add_license "$package" lexbor "$src/ext/lexbor/LICENSE"
            add_license "$package" lexbor-notice "$src/ext/lexbor/NOTICE"
            add_license "$package" uriparser "$src/ext/uri/uriparser/COPYING.BSD-3-Clause"
            ;;
    esac

    [ -f "$dynasm" ] || fail "license file not found for dynasm: $dynasm"
    awk '/^  copyright =/ { inside = 1; next } inside && /^\]\]/ { exit } inside' "$dynasm" \
        > "$package/licenses/dynasm.txt"
    grep -q "Permission is hereby granted" "$package/licenses/dynasm.txt" \
        || fail "no license text for DynASM in $dynasm"
}

build_php_dependencies() {
    ensure_pkgconf
    ensure_cmake
    ensure_ninja
    ensure_autoconf
    write_system_pkgconfigs

    build_openssl
    build_icu
    use_absolute_icu_install_names
    build_autotools_dependency oniguruma
    build_autotools_dependency libsodium
    build_cmake_dependency libzip \
        -DENABLE_COMMONCRYPTO=ON -DENABLE_GNUTLS=OFF -DENABLE_MBEDTLS=OFF -DENABLE_OPENSSL=OFF \
        -DENABLE_BZIP2=ON -DENABLE_LZMA=OFF -DENABLE_ZSTD=OFF \
        -DBUILD_TOOLS=OFF -DBUILD_REGRESS=OFF -DBUILD_OSSFUZZ=OFF -DBUILD_EXAMPLES=OFF -DBUILD_DOC=OFF
    build_autotools_dependency libpng
    build_cmake_dependency libjpeg-turbo -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_TURBOJPEG=OFF
    build_autotools_dependency libwebp \
        --disable-gl --disable-sdl --disable-png --disable-jpeg --disable-tiff --disable-gif --disable-wic
    build_autotools_dependency freetype \
        --without-harfbuzz --without-brotli --without-bzip2 --without-png --with-zlib=yes
    build_gettext
    build_autotools_dependency libyaml
    build_gmp
    build_cmake_dependency libmemcached \
        -DENABLE_SASL=OFF -DENABLE_BACKTRACE=OFF -DENABLE_DTRACE=OFF -DENABLE_MEMASLAP=OFF -DBUILD_TESTING=OFF
    build_openldap
    build_libpq
    build_imagemagick
    build_unixodbc
    build_tidy
}

make_script_relocatable() {
    local file="$1"

    # PHP 8.2 and 8.3 write extension_dir='...' in single quotes, where ${prefix} would not
    # expand, so such a line becomes double quoted.
    awk -v old="$PHP_PREFIX" '
        !done && /^prefix=/ { print "prefix=\"$(cd \"$(dirname \"$0\")/..\" && pwd)\""; done = 1; next }
        index($0, old) && /^[a-z_]+='\''[^'\''"$`]*'\''$/ { sub(/='\''/, "=\""); sub(/'\''$/, "\"") }
        { gsub(old, "${prefix}"); print }
    ' "$file" > "$file.new"
    mv "$file.new" "$file"
    chmod 755 "$file"

    if grep -q "$PHP_PREFIX" "$file"; then
        fail "$(basename "$file") still contains $PHP_PREFIX"
    fi
}

# A source from git, such as Imagick, can have the text @PACKAGE_VERSION@ where the package of PECL
# has the version. phpversion() then gives that text, and Composer reads it as version 0. So the
# build puts the version of package.xml there, as the PECL package does.
set_pecl_version() {
    local dir="$1" release files

    [ -f "$dir/package.xml" ] || return 0
    files="$(grep -rl '@PACKAGE_VERSION@' "$dir" --include='*.h' || true)"
    [ -n "$files" ] || return 0

    release="$(sed -n 's:.*<release>\([0-9][^<]*\)</release>.*:\1:p' "$dir/package.xml" | head -1)"
    [ -n "$release" ] || fail "no release version in $dir/package.xml"

    while IFS= read -r file; do
        sed -i '' "s/@PACKAGE_VERSION@/$release/g" "$file"
    done <<< "$files"
}

build_pecl_extension() {
    local package="$1" source_name="$2" dir
    shift 2

    log "Building the PECL extension ${source_name#pecl-} $(source_version "$source_name")"

    dir="$(unpack "$source_name")"
    set_pecl_version "$dir"
    compile_extension "$package" "$dir" "$@"
}

compile_extension() {
    local package="$1" dir="$2"
    shift 2

    (
        cd "$dir"
        run_logged phpize.log "$package/bin/phpize"
        run_logged configure.log ./configure --with-php-config="$package/bin/php-config" "$@"
        run_logged make.log make -j"$JOBS"
        run_logged install.log make install
    )
}

# packagize.sh is a script of the source. It copies the shared files into the folder of each of the
# two extensions.
build_sqlserver_extensions() {
    local package="$1" source_name dir name
    source_name="$(msphpsql_source "$2")"

    log "Building the extensions sqlsrv and pdo_sqlsrv $(source_version "$source_name")"

    dir="$(unpack "$source_name")"
    (cd "$dir/source" && run_logged packagize.log /bin/bash ./packagize.sh)

    for name in sqlsrv pdo_sqlsrv; do
        compile_extension "$package" "$dir/source/$name"
    done
}

build_extension() {
    local package="$1" source_name
    source_name="$(php_source "$2" "$3")"

    case "$3" in
        redis)
            build_pecl_extension "$package" "$source_name" --enable-redis-igbinary --disable-redis-lz4 --disable-redis-zstd
            ;;
        yaml)
            build_pecl_extension "$package" "$source_name" --with-yaml="$STAGE_DIR"
            ;;
        imagick)
            # The configure script of Imagick asks MagickWand-config for the libraries. That names
            # only the two libraries of ImageMagick. The libtool of PHP 8.5 and older then leaves
            # FreeType, libpng, libjpeg, libwebp and libzip out of the extension. The extension
            # takes their functions from the php binary, which has only the functions that GD
            # uses. A call of a function that is not there stops PHP. So the link line names each
            # static library.
            PKG_CONFIG="pkg-config --static" LDFLAGS="$LDFLAGS $(pkg-config --static --libs MagickWand)" \
                build_pecl_extension "$package" "$source_name" --with-imagick="$STAGE_DIR"
            ;;
        memcached)
            # libmemcached is C++. Its pkg-config file does not name the C++ library.
            LDFLAGS="$LDFLAGS -lc++" build_pecl_extension "$package" "$source_name" \
                --with-libmemcached-dir="$STAGE_DIR" --with-zlib-dir="$SDK_DIR/usr" \
                --disable-memcached-sasl --enable-memcached-igbinary
            ;;
        mongodb)
            PKG_CONFIG="pkg-config --static" build_pecl_extension "$package" "$source_name" \
                --with-mongodb-ssl=openssl --with-mongodb-zlib=system --with-mongodb-utf8proc=bundled \
                --with-mongodb-client-side-encryption=no --with-mongodb-sasl=no --with-mongodb-snappy=no --with-mongodb-zstd=no
            ;;
        swoole)
            # --enable-swoole-ftp and --with-swoole-ssh2 must stay out. swoole does not load next to the
            # ftp of PHP with the first one.
            PKG_CONFIG="pkg-config --static" build_pecl_extension "$package" "$source_name" \
                --enable-sockets --enable-mysqlnd --enable-swoole-curl --disable-brotli
            ;;
        *)
            build_pecl_extension "$package" "$source_name"
            ;;
    esac
}

# PHP 8.6 changed its license from the PHP License 3.01 to the BSD 3-Clause license.
php_license() {
    case "$1" in
        8.2|8.3|8.4|8.5) echo "PHP-3.01" ;;
        *) echo "BSD-3-Clause" ;;
    esac
}

build_product() {
    local minor="${1:-}" source_name version src install package opcache="" name

    [ -n "$minor" ] || fail "usage: ./build.sh php <8.2|8.3|8.4|8.5|8.6>"
    source_name="php-$minor"
    version="$(source_version "$source_name")"

    build_php_dependencies

    src="$(unpack "$source_name")"
    install="$WORK_DIR/php-install-$version"

    # From PHP 8.5 on, opcache is always built in.
    case "$minor" in
        8.2|8.3|8.4) opcache="--enable-opcache" ;;
    esac

    log "Configuring PHP $version"
    (
        cd "$src"
        export PKG_CONFIG="pkg-config --static"
        export CXXFLAGS="$CXXFLAGS -std=c++17"
        export LIBS="-framework CoreFoundation -lresolv"
        export PGSQL_CFLAGS="-I$LIBPQ_DIR/include"
        export PGSQL_LIBS="-L$LIBPQ_DIR/lib -lpq"
        run_logged configure.log ./configure \
            --prefix="$PHP_PREFIX" \
            --with-config-file-path="$PHP_PREFIX/etc" \
            --with-config-file-scan-dir="$PHP_PREFIX/etc/conf.d" \
            --disable-cgi \
            --disable-phpdbg \
            --enable-fpm \
            --without-pear \
            --enable-bcmath \
            --with-bz2="$SDK_DIR/usr" \
            --enable-calendar \
            --with-curl \
            --enable-exif \
            --enable-ftp \
            --enable-gd \
            --with-freetype \
            --with-jpeg \
            --with-webp \
            --with-gettext="$STAGE_DIR" \
            --with-gmp="shared,$STAGE_DIR" \
            --with-iconv="$SDK_DIR/usr" \
            --enable-intl \
            --with-ldap="$STAGE_DIR" \
            --enable-mbstring \
            --with-mysqli=mysqlnd \
            --with-pdo-mysql=mysqlnd \
            --with-openssl \
            --enable-pcntl \
            --with-pdo-sqlite \
            --with-pgsql="shared,$LIBPQ_DIR" \
            --with-pdo-pgsql="shared,$LIBPQ_DIR" \
            --with-sqlite3 \
            --with-libedit \
            --enable-soap \
            --enable-sockets \
            --with-sodium \
            --with-tidy="shared,$STAGE_DIR" \
            --with-xsl \
            --with-zip \
            --with-zlib \
            $opcache

        log "Building PHP $version"
        run_logged make.log make -j"$JOBS"

        rm -rf "$install"
        run_logged install.log make install INSTALL_ROOT="$install"
    )

    package="$(new_package_dir php "$version")"
    cp -R "$install$PHP_PREFIX/." "$package/"
    rm -rf "$package/php/man" "$package/etc"
    mkdir -p "$package/share" "$package/lib"
    cp "$src/php.ini-development" "$src/php.ini-production" "$package/share/"
    for library in icuuc icui18n icuio icudata intl gmp odbc odbcinst; do
        cp -a "$STAGE_DIR/lib/lib$library".*dylib "$STAGE_DIR/lib/lib$library.dylib" "$package/lib/"
    done

    make_script_relocatable "$package/bin/php-config"
    make_script_relocatable "$package/bin/phpize"

    if [ "$("$package/bin/php-config" --prefix)" != "$package" ]; then
        fail "php-config --prefix does not give the package folder"
    fi

    case "$("$package/bin/php-config" --extension-dir)" in
        "$package"/lib/php/extensions/*) ;;
        *) fail "php-config --extension-dir does not give a folder in the package" ;;
    esac

    for name in $(php_extensions "$minor"); do
        build_extension "$package" "$minor" "$name"
    done
    build_sqlserver_extensions "$package" "$minor"

    add_php_licenses "$package" "$src" "$minor"
    write_source_file "$package" "$source_name" $PHP_LIBRARIES "$(msphpsql_source "$minor")" \
        $(for name in $(php_extensions "$minor"); do php_source "$minor" "$name"; done)

    PACKAGE_REVISION="$PHP_REVISION" archive_package php "$version" "$(php_license "$minor")"
}
