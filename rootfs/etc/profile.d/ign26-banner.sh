case $- in
  *i*)
    if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != "dumb" ]; then
      printf '\033[1;31mIGOS\033[1;37m Nusantara 26 \033[0;33m(\033[1;32mCiremai\033[0;33m)\033[0m\n'
      printf -- '\033[1;30m---\033[0m\n'
    else
      printf 'IGOS Nusantara 26 (Ciremai)\n'
      printf -- '---\n'
    fi
    ;;
esac
