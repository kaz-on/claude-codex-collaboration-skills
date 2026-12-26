skill_link_error() {
  printf 'Error: %s\n' "$*" >&2
}

manage_skill_link() {
  local app_dir=$1 skill_name=$2
  shift 2

  local usage="Usage: ${0##*/} {install|uninstall}"
  if [[ $# -ne 1 ]]; then
    skill_link_error "$usage"
    return 2
  fi
  case $1 in
    -h|--help) printf '%s\n' "$usage"; return 0 ;;
    install|uninstall) ;;
    *) skill_link_error "$usage"; return 2 ;;
  esac

  if [[ -z ${HOME:-} ]]; then
    skill_link_error 'HOME is not set.'
    return 1
  fi

  local repo_dir
  if ! repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P); then
    skill_link_error 'Could not locate the repository.'
    return 1
  fi

  local source_dir="$repo_dir/skills/$skill_name" skills_dir="$HOME/$app_dir/skills"
  local link_path="$skills_dir/$skill_name" linked_here=false
  if [[ -L $link_path && $(readlink "$link_path") == "$source_dir" ]]; then
    linked_here=true
  elif [[ -e $link_path || -L $link_path ]]; then
    skill_link_error "A different file, directory, or symlink already exists at $link_path."
    return 1
  fi

  case $1 in
    install)
      if [[ ! -f $source_dir/SKILL.md ]]; then
        skill_link_error "Could not find $source_dir/SKILL.md."
        return 1
      fi
      if [[ $linked_here == true ]]; then
        printf 'Already installed: %s -> %s\n' "$link_path" "$source_dir"
      elif mkdir -p "$skills_dir" && ln -s "$source_dir" "$skills_dir/"; then
        printf 'Installed: %s -> %s\n' "$link_path" "$source_dir"
      else
        skill_link_error "Could not create the symlink at $link_path."
        return 1
      fi
      ;;
    uninstall)
      if [[ $linked_here == false ]]; then
        printf 'Already uninstalled: %s\n' "$link_path"
      elif rm "$link_path"; then
        printf 'Uninstalled: %s\n' "$link_path"
      else
        skill_link_error "Could not remove the symlink at $link_path."
        return 1
      fi
      ;;
  esac
}
