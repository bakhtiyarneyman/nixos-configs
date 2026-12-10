{
  python3,
  runCommand,
}:
runCommand "swaybar-powerline" {
  nativeBuildInputs = [(python3.withPackages (ps: [ps.fonttools]))];
} ''
  fontDir="$out/share/fonts/truetype"
  mkdir -p "$fontDir"
  python3 ${../swaybar/make-powerline-font.py} "$fontDir/PowerlineSeparator.ttf"
''
