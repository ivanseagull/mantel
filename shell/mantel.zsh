# Mantel shell integration for zsh.
#
# Reports when a command starts, how it ended and where the shell is, with the
# OSC 133 and OSC 7 marks that iTerm2, kitty and WezTerm read as well.
#
# Add this to ~/.zshrc:
#
#     source /path/to/mantel.zsh

[[ -o interactive ]] || return 0
[[ $TERM_PROGRAM == Mantel ]] || return 0

# Sourcing the file twice would report every command twice.
(( ${+_mantel_loaded} )) && return 0
typeset -g _mantel_loaded=1

autoload -Uz add-zsh-hook

_mantel_mark() {
  printf '\e]%s\a' $1
}

# A file url keeps only the unreserved characters, the rest is percent encoded.
# no_multibyte walks the path byte by byte, which is what the encoding needs.
_mantel_encode() {
  emulate -L zsh -o no_multibyte
  local text=$1 index byte hex
  REPLY=

  for (( index = 1; index <= ${#text}; index++ )); do
    byte=$text[index]
    case $byte in
      ([A-Za-z0-9/._~-]) REPLY+=$byte ;;
      (*) printf -v hex '%%%02X' "'$byte"; REPLY+=$hex ;;
    esac
  done
}

# A command line can hold the separator, a backslash or a newline, and all
# three leave as \xHH, the way VS Code writes them. Everything above ascii
# stays as it is, so a command in any language arrives whole.
_mantel_escape() {
  emulate -L zsh -o no_multibyte
  local text=$1 index byte hex
  REPLY=

  for (( index = 1; index <= ${#text}; index++ )); do
    byte=$text[index]
    case $byte in
      (';'|'\'|[$'\001'-$'\037']|$'\177') printf -v hex '\\x%02X' "'$byte"; REPLY+=$hex ;;
      (*) REPLY+=$byte ;;
    esac
  done
}

_mantel_report_directory() {
  _mantel_encode $PWD
  printf '\e]7;file://%s%s\a' $HOST $REPLY
}

_mantel_preexec() {
  typeset -g _mantel_running=1
  # The line as it was typed, before aliases are expanded into something the
  # person never wrote.
  _mantel_escape $1
  _mantel_mark "633;E;$REPLY"
  _mantel_mark '133;C'
}

_mantel_precmd() {
  local exit_code=$?

  # Enter on an empty line runs nothing, and the pill should not blink for it.
  if (( ${+_mantel_running} )); then
    unset _mantel_running
    _mantel_mark "133;D;$exit_code"
  fi

  _mantel_mark '133;A'
  _mantel_report_directory
}

add-zsh-hook preexec _mantel_preexec
add-zsh-hook precmd _mantel_precmd

# The exit code belongs to the command that just ran, so this hook has to read
# it before another precmd function overwrites it.
precmd_functions=(_mantel_precmd ${precmd_functions:#_mantel_precmd})
