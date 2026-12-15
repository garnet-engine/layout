# Builds the vendored Yoga static library for the host toolchain.
#
# Run from the shard root: `crystal run native/build.cr`.
#
# On POSIX systems this delegates to `native/Makefile` (C++20 compiler and
# `ar`), producing `native/libgarnet-yoga.a`. On Windows it compiles with the
# MSVC toolchain into `native/garnet-yoga.lib`. When `cl.exe` is not already on
# `PATH`, the Visual Studio environment is loaded through `vcvars64.bat`,
# located with `vswhere.exe`.

NATIVE = Path[__DIR__]

def fail(message : String) : NoReturn
  STDERR.puts "garnet-layout native build: #{message}"
  exit 1
end

{% if flag?(:win32) %}
  OUTPUT = NATIVE / "garnet-yoga.lib"

  def sources : Array(String)
    Dir.cd(NATIVE) { (Dir.glob("vendor/yoga/**/*.cpp") + ["bridge.cpp"]).sort! }
  end

  def up_to_date? : Bool
    return false unless File.exists?(OUTPUT)
    built = File.info(OUTPUT).modification_time
    Dir.cd(NATIVE) do
      (Dir.glob("vendor/yoga/**/*.{cpp,h}") + ["bridge.cpp"]).all? { |file| File.info(file).modification_time <= built }
    end
  end

  def vcvars : String?
    root = ENV["ProgramFiles(x86)"]? || "C:\\Program Files (x86)"
    vswhere = Path[root, "Microsoft Visual Studio", "Installer", "vswhere.exe"]
    return nil unless File.exists?(vswhere)
    output = IO::Memory.new
    status = Process.run(vswhere.to_s, [
      "-latest", "-products", "*",
      "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
      "-property", "installationPath",
    ], output: output)
    install = output.to_s.lines.first?.try(&.strip)
    return nil unless status.success? && install && !install.empty?
    script = Path[install, "VC", "Auxiliary", "Build", "vcvars64.bat"]
    File.exists?(script) ? script.to_s : nil
  end

  def build_commands(files : Array(String)) : Array(String)
    objects = "obj\\"
    compile = ["cl", "/nologo", "/c", "/O2", "/std:c++20", "/EHsc", "/MD", "/MP",
               "/Ivendor", "/Fo#{objects}"] + files.map(&.gsub('/', '\\'))
    archive = ["lib", "/nologo", "/OUT:garnet-yoga.lib", "#{objects}*.obj"]
    [compile.join(' '), archive.join(' ')]
  end

  files = sources
  fail "no Yoga sources under #{NATIVE / "vendor"}" if files.empty?
  exit 0 if up_to_date?

  Dir.mkdir_p(NATIVE / "obj")
  lines = ["@echo off", "cd /d \"#{NATIVE}\""]
  unless Process.find_executable("cl")
    script = vcvars || fail "cl.exe is not on PATH and no Visual Studio C++ toolchain was found"
    lines << "call \"#{script}\" >nul || exit /b 1"
  end
  build_commands(files).each { |command| lines << "#{command} || exit /b 1" }

  batch = File.tempfile("garnet-yoga", ".bat") { |file| file.puts lines.join("\r\n") }
  begin
    status = Process.run("cmd.exe", ["/d", "/c", batch.path], output: :inherit, error: :inherit)
    fail "MSVC build failed" unless status.success?
  ensure
    batch.delete
  end
{% else %}
  status = Process.run("make", ["-C", NATIVE.to_s], output: :inherit, error: :inherit)
  fail "make failed" unless status.success?
{% end %}
