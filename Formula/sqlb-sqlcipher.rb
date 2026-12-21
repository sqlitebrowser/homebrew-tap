class SqlbSqlcipher < Formula
  desc "SQLite extension providing 256-bit AES encryption"
  homepage "https://www.zetetic.net/sqlcipher/"
  url "https://github.com/sqlcipher/sqlcipher/archive/refs/tags/v4.22.0.tar.gz"
  # version "4.22.0"
  sha256 "da37fa00352b7f95fbea49edbe564bceb6279ba780fe011caf6c3bf4d9807089"
  license all_of: ["BSD-3-Clause", "blessing"]
  head "https://github.com/sqlcipher/sqlcipher.git", branch: "master"

  livecheck do
    url :stable
    strategy :github_latest
  end

  bottle do
    root_url "https://github.com/sqlitebrowser/homebrew-tap/releases/download/sqlb-sqlcipher-4.22.0"
    sha256 cellar: :any, arm64_golden_gate: "ad8b68d8d9372622a79b7757b88a6d41faeabf05ab25c6a93a7e04e84def0ff8"
    sha256 cellar: :any, arm64_tahoe:       "51b54f7ffbb91c39873606fbf7b328fbf2f2e41bb137d53aad6967121a13dbec"
    sha256 cellar: :any, arm64_sequoia:     "07fe3834d0b60aa2a75fa5c6152a06bf155813a67d220a8d7f895fc9a61763ce"
  end

  depends_on "sqlitebrowser/tap/sqlb-icu4c" => :build
  depends_on arch: :arm64
  depends_on "sqlitebrowser/tap/sqlb-openssl@3"

  # Build scripts require tclsh. `--disable-tcl` only skips building extension
  uses_from_macos "tcl-tk" => :build
  uses_from_macos "sqlite"
  uses_from_macos "zlib"

  def install
    # Determine the minimum macOS version.
    # Match the required version of the DB Browser for SQLite app.
    ENV["MACOSX_DEPLOYMENT_TARGET"] = "10.13"
    ENV.append "CPPFLAGS", "-mmacosx-version-min=10.13"
    ENV.append "LDFLAGS", "-mmacosx-version-min=10.13"

    # Under `make`, Homebrew's compiler shim drops `-arch` flags unless they
    # are explicitly permitted, which turns the x86_64 build into arm64.
    ENV.permit_arch_flags

    icu4c = Formula["sqlitebrowser/tap/sqlb-icu4c"]
    icu_args = %W[
      --with-icu-cflags=-I#{icu4c.opt_include}
      --with-icu-ldflags=-L#{icu4c.opt_lib}\ -licui18n\ -licuuc\ -licudata\ -lc++
    ]

    # Keep these flags in sync with the ones in sqlb-sqlite.rb so that the
    # SQLite and SQLCipher builds of DB Browser for SQLite behave the same.
    # Intentional differences, required by SQLCipher itself: SQLITE_HAS_CODEC,
    # SQLITE_EXTRA_* and SQLITE_TEMP_STORE=2 (set by `--with-tempstore=yes`).
    # Used for both the x86_64 and the arm64 builds below.
    cflags = %w[
      -DSQLITE_ENABLE_API_ARMOR=1
      -DSQLITE_ENABLE_COLUMN_METADATA=1
      -DSQLITE_ENABLE_DBSTAT_VTAB=1
      -DSQLITE_ENABLE_FTS3=1
      -DSQLITE_ENABLE_FTS3_PARENTHESIS=1
      -DSQLITE_ENABLE_FTS5=1
      -DSQLITE_ENABLE_GEOPOLY=1
      -DSQLITE_ENABLE_MATH_FUNCTIONS=1
      -DSQLITE_ENABLE_MEMORY_MANAGEMENT=1
      -DSQLITE_ENABLE_RTREE=1
      -DSQLITE_ENABLE_SNAPSHOT=1
      -DSQLITE_ENABLE_STAT4=1
      -DSQLITE_ENABLE_UNLOCK_NOTIFY=1
      -DSQLITE_HAS_CODEC
      -DSQLITE_MAX_ATTACHED=125
      -DSQLITE_MAX_VARIABLE_NUMBER=250000
      -DSQLITE_SOUNDEX=1
      -DSQLITE_USE_URI=1
      -DSQLITE_EXTRA_INIT=sqlcipher_extra_init
      -DSQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown
    ].join(" ")

    # CFLAGS and LDFLAGS given to configure override the environment ones, so
    # `-arch x86_64` has to be passed here explicitly. With it, no Rosetta 2
    # (`arch -x86_64`) is needed to build the x86_64 slice.
    args = %W[
      --prefix=#{prefix}/darwin64-x86_64-cc
      --disable-tcl
      --dll-basename=libsqlcipher
      --enable-load-extension
      --includedir=#{include}/sqlcipher
      --with-tempstore=yes
    ] + icu_args
    args << "LDFLAGS=-arch x86_64 -lcrypto"
    args << "CFLAGS=-arch x86_64 #{cflags}"

    system "./configure", *args
    system "make"
    ENV.deparallelize { system "make", "install" }

    args = %W[
      --prefix=#{prefix}
      --disable-tcl
      --dll-basename=libsqlcipher
      --enable-load-extension
      --includedir=#{include}/sqlcipher
      --with-tempstore=yes
      LDFLAGS=-lcrypto
    ] + icu_args
    args << "CFLAGS=#{cflags}"

    system "make", "clean"
    system "./configure", *args
    system "make"
    ENV.deparallelize { system "make", "install" }

    # Merge the x86_64 build into the arm64 one so that the shared library, the
    # static library and the shell are all universal. The merged file replaces
    # the real file, so the symlinks pointing to it stay valid.
    # ruby-macho cannot be used here because it does not handle `ar` archives.
    x86_64_prefix = prefix/"darwin64-x86_64-cc"
    [lib/"libsqlite3.0.dylib", lib/"libsqlite3.a", bin/"sqlite3"].each do |path|
      universal = buildpath/"universal-#{path.basename}"
      system "/usr/bin/lipo", "-create", path, x86_64_prefix/path.relative_path_from(prefix),
             "-output", universal
      mv universal, path.realpath
    end
    rm_r x86_64_prefix

    # Modify file names to avoid conflicting with sqlite. Similar to
    # * Debian  - https://salsa.debian.org/debian/sqlcipher/-/blob/master/debian/rules
    # * Liguros - https://gitlab.com/liguros/liguros-repo/-/blob/develop/dev-db/sqlcipher/sqlcipher-4.12.0.ebuild
    # * OpenBSD - https://codeberg.org/OpenBSD/ports/src/branch/master/databases/sqlcipher/Makefile
    [
      bin/"sqlite3",
      man1/"sqlite3.1",
      lib/"pkgconfig/sqlite3.pc",
      lib/"libsqlite3.a",
      lib/shared_library("libsqlcipher"),
      *lib.glob(shared_library("libsqlite3", "*")),
    ].each do |path|
      basename = path.basename.sub("sqlite3", "sqlcipher")
      if path.symlink?
        source = path.readlink.sub("sqlite3", "sqlcipher")
        rm(path)
        path.dirname.install_symlink source => basename
      else
        path.dirname.install path => basename
      end
    end
    inreplace lib/"pkgconfig/sqlcipher.pc", "-lsqlite3", "-lsqlcipher"

    pkgshare.mkpath
    cp icu4c.opt_prefix/"LICENSE", pkgshare/"LICENSE-ICU"
  end

  test do
    path = testpath/"school.sql"
    path.write <<~EOS
      create table students (name text, age integer);
      insert into students (name, age) values ('Bob', 14);
      insert into students (name, age) values ('Sue', 12);
      insert into students (name, age) values ('Tim', json_extract('{"age": 13}', '$.age'));
      select name from students order by age asc;
    EOS

    names = shell_output("#{bin}/sqlcipher < #{path}").strip.split("\n")
    assert_equal %w[Sue Tim Bob], names

    # Check that the ICU extension is enabled.
    assert_equal "ДВА", shell_output("#{bin}/sqlcipher :memory: \"select upper('два');\"").strip

    # Check that the soundex() function is enabled.
    assert_equal "R163", shell_output("#{bin}/sqlcipher :memory: \"select soundex('Robert');\"").strip

    # Check all the compile options that are kept in sync with sqlb-sqlite.
    options = shell_output("#{bin}/sqlcipher :memory: \"pragma compile_options;\"").split("\n")
    %w[
      ENABLE_API_ARMOR
      ENABLE_COLUMN_METADATA
      ENABLE_DBSTAT_VTAB
      ENABLE_FTS3
      ENABLE_FTS3_PARENTHESIS
      ENABLE_FTS5
      ENABLE_GEOPOLY
      ENABLE_MATH_FUNCTIONS
      ENABLE_MEMORY_MANAGEMENT
      ENABLE_RTREE
      ENABLE_SNAPSHOT
      ENABLE_STAT4
      ENABLE_UNLOCK_NOTIFY
      MAX_ATTACHED=125
      MAX_VARIABLE_NUMBER=250000
      SOUNDEX
      USE_URI
    ].each { |option| assert_includes options, option }

    # Check that the x86_64 slice of the shell runs (under Rosetta 2) and is built
    # with the same compile options as the arm64 one.
    x86_64_options = shell_output("arch -x86_64 #{bin}/sqlcipher :memory: \"pragma compile_options;\"").split("\n")
    assert_equal options, x86_64_options

    # Check that every installed library and the shell contain both x86_64 and
    # arm64 slices, so that no single-architecture leftovers are installed.
    files = [lib/"libsqlcipher.0.dylib", lib/"libsqlcipher.a", bin/"sqlcipher"] | lib.glob("*.{a,dylib}")
    files.each do |file|
      archs = shell_output("lipo -archs #{file}").split
      assert_equal %w[arm64 x86_64], archs.sort, "#{file} is not universal"
    end
  end
end
