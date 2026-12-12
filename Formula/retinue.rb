class Retinue < Formula
  desc "Linux game companions, overlays, CLI, and desktop tools"
  homepage "https://github.com/ZeeWanderer/retinue"
  url "https://github.com/ZeeWanderer/retinue.git",
      tag:      "v0.4.0",
      revision: "c15577d92924f562c205eb0b02123811b6a35308"
  license "Apache-2.0"
  head "https://github.com/ZeeWanderer/retinue.git", branch: "master"

  bottle do
    root_url "https://ghcr.io/v2/zeewanderer/sundries"
    manifest_sha256 "c92e7bc690ad293f95dead61040434cfcf3c6c9c8abce5c4481c7c7e19bab1b9"
    sha256 cellar: :any, x86_64_linux: "69e999cca9ce462654e08b07791c32b77c7097408a0aa12ccbe4228e09ae3237"
  end

  depends_on "cmake" => :build
  depends_on "erlang" => :build
  depends_on "llvm" => :build
  depends_on "mingw-w64" => :build
  depends_on "patchelf" => :build
  depends_on "pkgconf" => :build
  depends_on "python@3.14" => :build
  depends_on "rebar3" => :build
  depends_on "rust" => :build
  depends_on "sccache" => :build
  depends_on arch: :x86_64
  depends_on "libxkbcommon"
  depends_on :linux
  depends_on "ncurses"
  depends_on "openssl@4"
  depends_on "tesseract"
  depends_on "wayland"
  depends_on "zlib-ng-compat"

  service do
    state_dir = Pathname.new(Dir.home)/".local/state/retinue"
    log_dir = state_dir/"daemon-log"
    name linux: "retinue-daemon"
    run [opt_libexec/"bin/retinue-daemon", "foreground"]
    keep_alive crashed: true
    restart_delay 2
    working_dir state_dir
    log_path log_dir/"daemon.log"
    error_log_path log_dir/"daemon.log"
    environment_variables(
      RETINUE_PACKAGE_MANAGER:    "homebrew",
      RETINUE_DAEMON_IDLE_POLICY: "persistent",
      RETINUE_BUILD_FLAVOR:       "prod",
      RETINUE_INSTALL_ROOT:       opt_libexec,
      RETINUE_UPDATE_ROOT:        opt_libexec,
      RUNNER_LOG_DIR:             log_dir,
      ERL_CRASH_DUMP:             state_dir/"erl_crash.dump",
      LD_PRELOAD:                 "",
      LD_LIBRARY_PATH:            "",
      STEAM_RUNTIME:              "",
      STEAM_RUNTIME_LIBRARY_PATH: "",
    )
  end

  def install
    ENV.runtime_cpu_detection
    ENV.llvm_clang
    ENV.prepend_path "PATH", formula_opt_libexec("python@3.14")/"bin"
    # Retain the old cache namespace across the formula rename.
    cache_root = HOMEBREW_CACHE/"wfcli-build"
    sccache_dir = cache_root/"sccache"
    sccache_socket = cache_root/"sccache.sock"
    cache_root.mkpath
    sccache_dir.mkpath
    ln_s cache_root, buildpath/".cache" if cache_root != buildpath/".cache"

    ENV["CARGO_HOME"] = cache_root/"cargo"
    ENV["CMAKE_C_COMPILER_LAUNCHER"] = formula_opt_bin("sccache")/"sccache"
    ENV["CMAKE_CXX_COMPILER_LAUNCHER"] = formula_opt_bin("sccache")/"sccache"
    ENV["LLVM_ROOT"] = formula_opt_prefix("llvm")
    ENV["RUSTC_WRAPPER"] = formula_opt_bin("sccache")/"sccache"
    ENV["SCCACHE_BASEDIRS"] = buildpath
    ENV["SCCACHE_CACHE_SIZE"] = "2G"
    ENV["SCCACHE_DIR"] = sccache_dir
    ENV["SCCACHE_SERVER_UDS"] = sccache_socket

    sccache = formula_opt_bin("sccache")/"sccache"
    begin
      system "make", "prod"
      system sccache, "--show-stats"
    ensure
      quiet_system sccache, "--stop-server"
    end

    # The desktop and overlay hosts can load Wayland libraries at runtime.
    ui_rpath = %w[libxkbcommon wayland].map { |dependency| formula_opt_lib(dependency) }.join(File::PATH_SEPARATOR)
    %w[wfgui wfcompanion poe2companion].each do |client|
      system "patchelf", "--add-rpath", ui_rpath, "prod/bin/#{client}"
    end
    libexec.install Dir["prod/*"]
    %w[retinue retinue-daemon retinue-inspect wfcli poe2cli arccli
       wfcompanion poe2companion arccompanion wfinspect wf-luau-decompiler wfgui].each do |command|
      bin.install_symlink libexec/"bin"/command
    end
    %w[retinue wfcli poe2cli arccli].each do |command|
      bash_completion.install_symlink libexec/"share/bash-completion/completions/#{command}.bash" => command
    end
    pkgshare.install "scripts/migrate-wfcli-storage"
  end

  def caveats
    <<~EOS
      Steam launch options:
        Warframe: wfcompanion launch -- %command%
        PoE2:     poe2companion launch -- %command%

      Register the Warframe desktop launcher with: wfcli gui install
      Check companion health with: retinue doctor

      Disable any legacy wfdaemon.service before starting Retinue.
      To copy legacy wfcli settings and saved builds, close all clients and daemons,
      then review: #{opt_pkgshare}/migrate-wfcli-storage --dry-run
      Apply with --apply. Original data is retained; existing targets are not overwritten.
    EOS
  end

  test do
    assert_match "doctor", shell_output("env PATH=/usr/bin:/bin #{bin}/retinue --help")
    assert_match "retinue warframe <command>", shell_output("env PATH=/usr/bin:/bin #{bin}/wfcli --help")
    assert_match "companion", shell_output("#{bin}/poe2cli --help")
    assert_match "companion", shell_output("#{bin}/arccli --help")
    assert_match "Linux/Proton", shell_output("#{bin}/wfcompanion --help")
    %w[poe2companion arccompanion wfgui].each do |client|
      assert_match version.to_s, shell_output("#{bin}/#{client} --version")
    end
    assert_match "process inspection", shell_output("#{bin}/retinue-inspect --help")
    assert_match "process inspection", shell_output("#{bin}/wfinspect --help")
    system bin/"wfgui", "--fixture", "--screenshot", testpath/"foundry.png"
    assert_equal "89504e470d0a1a0a", (testpath/"foundry.png").binread(8).unpack1("H*")
    assert_predicate libexec/"libexec/retinue_daemon/bin/retinue_daemon", :executable?
    assert_equal 1, Dir[libexec/"libexec/retinue_daemon/erts-*/bin/epmd"].length
    release = libexec/"libexec/retinue_daemon"
    erl = Dir[release/"erts-*/bin/erl"].fetch(0)
    system erl, "-boot", release/"releases/#{version}/start_clean", "-noshell", "-eval", <<~ERLANG
      {ok, _} = application:ensure_all_started(ssl),
      <<"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad">> =
        binary:encode_hex(crypto:hash(sha256, <<"abc">>), lowercase),
      halt().
    ERLANG
    assert_predicate pkgshare/"migrate-wfcli-storage", :executable?
  end
end
