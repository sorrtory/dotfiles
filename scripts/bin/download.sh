#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: download [OPTIONS] URL... [-- BACKEND_OPTIONS...]

  download 'https://www.mediafire.com/folder/...'
  download --using gallery-dl URL -- -D ./images
  download --using yandex-disk 'https://short.example/link'
  download --as mp3 'https://youtu.be/...'
  download --no-proxy 'https://disk.yandex.ru/d/...'

The URL picks a backend and its default output. Use --using BACKEND to
choose one explicitly. For unknown sites, use the terminal picker or --using.

  yt-dlp       Video from YouTube, Vimeo, TikTok and Twitch, or audio from
               SoundCloud and Bandcamp.
  gallery-dl   Original media from Pinterest, Instagram, Imgur, Pixiv and
               other galleries.
  spotdl       MP3 with Spotify metadata from Spotify links or the saved query.
  gdown        Google Drive and Docs files or folders. One URL per run.
  mdrs         MediaFire files and folders in a fresh mediafire.* directory.
  aria2c       Direct file URLs and recognized Yandex.Disk links.

Use --using yandex-disk for links that redirect to a public Yandex.Disk share.

Options
  --as TYPE                       Choose a result supported by the backend.
  --spotify-meta                  Match a YouTube link using Spotify metadata.
  --slow                          Pace gallery-dl requests and downloads.
  --cookies FILE                  Use a cookie jar.
  --cookies-from-browser BROWSER  Read cookies from a supported browser.
  -f, --firefox                   Read Firefox cookies.
  --no-proxy                      Use a direct connection.
  --                              Pass the remaining options to the backend.

Results for --as
  yt-dlp      original, audio, video, mp3, m4a, opus, flac, wav, aac, alac,
              vorbis (ogg), mp4, mkv, webm, mov
  spotdl      mp3, flac, ogg, opus, m4a, wav
  gallery-dl  original, jpg, png
  File backends accept file or original. Use convert-to gif on a local clip.

Destination options go after --, such as -P for yt-dlp, -D for gallery-dl,
-d for aria2c, -O for gdown, or -o for mdrs. Use --no-proxy or PROXY= to
bypass the proxy configured in $PROXY.

For MediaFire, rerun with -- -o DIR to resume in the same directory.
Add -m 1 after -- to download one file at a time and reduce rate limiting.
USAGE
}

die() {
  printf 'download: %s\n' "$1" >&2
  exit 1
}

# Builds the shell snippet gallery-dl runs once per downloaded file, with the
# path substituted for {} and shell-quoted. gallery-dl has no image
# post-processor of its own, so driving ImageMagick from here is upstream's
# own documented answer.
#
# The original is removed only after a conversion that both succeeded and wrote
# a non-empty file. Conversion goes to a sibling temporary file, and an atomic
# hard-link claims the final name without replacing anything already there. A
# failure warns and returns non-zero, which gallery-dl treats as a warning, so
# one bad file does not end the run. Formats outside the list are left alone. So
# is anything holding more than one frame: webp, avif, heic and tiff all can,
# and ImageMagick exits 0 while writing name-0, name-1 and so on, leaving the
# single name promised absent and strays gallery-dl knows nothing about beside
# it. Extension alone cannot tell, so the frame count is read.
#
# Single quotes throughout: every expansion belongs to the shell gallery-dl
# starts, not to this one.
# shellcheck disable=SC2016
converter() {
  local target=$1 sources=$2 quality=''
  if [[ $target == jpg ]]; then
    quality=' -quality 95'
  fi
  printf '%s' '
  source_path={}
  extension=$(printf %s "${source_path##*.}" | tr "[:upper:]" "[:lower:]")

  case $extension in
  '"$sources"') ;;
  *) exit 0 ;;
  esac

  frames=$(magick identify -format "%n\n" "$source_path" 2>/dev/null | head -1)
  case ${frames:-1} in
  1) ;;
  *) exit 0 ;;
  esac

  target_path="${source_path%.*}.'"$target"'"
  if [ -e "$target_path" ] || [ -L "$target_path" ]; then
    printf "download: kept %s, target already exists: %s\n" \
      "$source_path" "$target_path" >&2
    exit 1
  fi

  temp_path=$(mktemp -- "$target_path.tmp.XXXXXX.'"$target"'") || exit 1
  trap '\''rm -f -- "$temp_path"'\'' EXIT HUP INT TERM
  if magick "$source_path"'"$quality"' "$temp_path" && [ -s "$temp_path" ]
  then
    chmod --reference="$source_path" "$temp_path" || exit 1
    if ln -- "$temp_path" "$target_path"; then
      rm -f -- "$temp_path"
      trap - EXIT HUP INT TERM
      rm -f -- "$source_path"
    else
      printf "download: kept %s, target already exists: %s\n" \
        "$source_path" "$target_path" >&2
      exit 1
    fi
  else
    printf "download: kept %s, conversion failed\n" "$source_path" >&2
    exit 1
  fi
'
}

as=''
using=''
spotify_meta=0
slow=0
cookies=''
browser=''
declare -a urls=() backend_options=() rest=()
while (($#)); do
  case $1 in
  -h | --help) usage; exit 0 ;;
  -f | --firefox) browser=firefox; shift ;;
  --as | --using | --cookies | --cookies-from-browser)
    [[ $# -ge 2 && -n $2 ]] || die "$1 needs a value"
    case $1 in
    --as) as=$2 ;;
    --using) using=$2 ;;
    --cookies) cookies=$2 ;;
    --cookies-from-browser) browser=$2 ;;
    esac
    shift 2
    ;;
  --as=*) as=${1#*=}; [[ -n $as ]] || die '--as needs a value'; shift ;;
  --using=*) using=${1#*=}; [[ -n $using ]] || die '--using needs a value'; shift ;;
  --cookies=*) cookies=${1#*=}; [[ -n $cookies ]] || die '--cookies needs a file'; shift ;;
  --cookies-from-browser=*) browser=${1#*=}; [[ -n $browser ]] || die '--cookies-from-browser needs a browser'; shift ;;
  --spotify-meta) spotify_meta=1; shift ;;
  --slow) slow=1; shift ;;
  --no-proxy) PROXY=''; shift ;;
  --)
    shift
    backend_options=("$@")
    break
    ;;
  -*) die "unknown option '$1'; put backend options after --" ;;
  *) urls+=("$1"); shift ;;
  esac
done

((${#urls[@]})) || die 'no URL given; try download URL'
[[ -z $cookies || -z $browser ]] || die 'choose either --cookies or --cookies-from-browser'

case $as in
'' | original | audio | video | file | mp3 | m4a | opus | flac | wav | aac | alac | vorbis | ogg | mp4 | mkv | webm | mov | jpg | png) ;;
gif) die "gif is a convert-to target: try 'download URL' then 'convert-to gif FILE'" ;;
*) die "unknown --as value '$as'; run 'download --help' for the list" ;;
esac
case $using in
'' | yt-dlp | gallery-dl | aria2c | yandex-disk | spotdl | gdown | mdrs) ;;
*) die "unknown backend '$using'. Run 'download --help' for the list" ;;
esac

# Match a listed domain or one of its subdomains, never a lookalike suffix.
host_matches_any() {
  local host=$1 domain
  shift
  for domain in "$@"; do
    [[ $host == "$domain" || $host == *".$domain" ]] && return 0
  done
  return 1
}

is_yandex_link() {
  [[ $1 =~ ^https?://([[:alnum:].-]+)/ ]] &&
    host_matches_any "${BASH_REMATCH[1],,}" disk.yandex.ru disk.yandex.com yadi.sk
}

# This table expresses the operator's default result for a source, not a
# duplicate of either backend's supported-sites list. Unknown pages are never
# treated as plain files: that could silently save an HTML error page.
guess_source() {
  local url=$1 host path extension
  guessed_backend='' guessed_as=''
  case $url in
  spotify:* | saved) guessed_backend=spotdl; guessed_as=mp3; return ;;
  esac
  [[ $url =~ ^https?://([^/:?#]+) ]] || return 0
  host=${BASH_REMATCH[1],,}

  if host_matches_any "$host" spotify.com spotify.link; then
    guessed_backend=spotdl; guessed_as=mp3
  elif host_matches_any "$host" youtube.com youtu.be youtube-nocookie.com \
    vimeo.com tiktok.com twitch.tv; then
    guessed_backend=yt-dlp; guessed_as=video
  elif host_matches_any "$host" soundcloud.com on.soundcloud.com bandcamp.com; then
    guessed_backend=yt-dlp; guessed_as=audio
  elif host_matches_any "$host" pinterest.com pin.it instagram.com imgur.com \
    pixiv.net e621.net danbooru.donmai.us artstation.com deviantart.com \
    flickr.com; then
    guessed_backend=gallery-dl; guessed_as=original
  elif host_matches_any "$host" drive.google.com docs.google.com; then
    guessed_backend=gdown; guessed_as='file'
  elif [[ $host =~ ^download[0-9]+\.mediafire(cdn)?\.com$ ]]; then
    guessed_backend=aria2c; guessed_as='file'
  elif host_matches_any "$host" mediafire.com &&
    [[ $url =~ ^https?://[^/]+/(file|file_premium|folder|download)/ ]]; then
    guessed_backend=mdrs; guessed_as='file'
  elif is_yandex_link "$url"; then
    guessed_backend=aria2c; guessed_as='file'
  else
    path=${url%%[?#]*}
    extension=${path##*.}
    case ${extension,,} in
    jpg | jpeg | png | gif | webp | avif | pdf | zip | 7z | tar | gz | \
      mp3 | m4a | flac | mp4 | mkv | webm)
      guessed_backend=aria2c; guessed_as='file' ;;
    esac
  fi
}

pick_backend() {
  [[ -t 0 && -t 2 ]] ||
    die "cannot guess '$1' without a terminal, so use --using BACKEND (see 'download --help')"
  local choice
  choice=$(printf '%s\n' 'yt-dlp  video/audio' 'gallery-dl  galleries/posts' 'aria2c  direct files' |
    fzf --height=8 --layout=reverse --no-multi --prompt='Downloader > ') || exit 130
  [[ -n $choice ]] || exit 130
  case $choice in
  yt-dlp*) guessed_backend=yt-dlp; guessed_as=video ;;
  gallery-dl*) guessed_backend=gallery-dl; guessed_as=original ;;
  aria2c*) guessed_backend=aria2c; guessed_as='file' ;;
  esac
}

backend=''
default_as=''
for index in "${!urls[@]}"; do
  url=${urls[index]}
  mediafire_url=$url
  # mdrs reads keys from a share path, while older MediaFire links put them in the query.
  if [[ $url =~ ^https?://(www\.)?mediafire\.com/?\?([a-zA-Z0-9]{13}|[a-zA-Z0-9]{15})$ ]]; then
    key=${BASH_REMATCH[2]}
    case ${#key} in
    13) mediafire_url="https://www.mediafire.com/folder/$key" ;;
    15) mediafire_url="https://www.mediafire.com/file/$key" ;;
    esac
  fi
  guess_source "$mediafire_url"
  source_backend=$guessed_backend
  if [[ -n $using ]]; then
    guessed_backend=$using
    case $using in
    yt-dlp) [[ $source_backend == yt-dlp ]] || guessed_as=video ;;
    gallery-dl) guessed_as=original ;;
    aria2c | yandex-disk | gdown | mdrs) guessed_as='file' ;;
    spotdl) guessed_as=mp3 ;;
    esac
  elif ((spotify_meta)); then
    guessed_backend=spotdl; guessed_as=mp3
  elif [[ -z $guessed_backend ]]; then
    pick_backend "$url"
  fi
  if [[ -n $backend && ( $backend != "$guessed_backend" || ( -z $as && $default_as != "$guessed_as" ) ) ]]; then
    die 'URLs need different downloaders or defaults; run them separately or set --as and --using'
  fi
  backend=$guessed_backend
  default_as=$guessed_as
  if [[ $backend == mdrs ]]; then
    urls[index]=$mediafire_url
  fi
done
[[ -n $as ]] || as=$default_as
[[ $slow == 0 || $backend == gallery-dl ]] || die '--slow requires gallery-dl'

case $backend in
yt-dlp)
  case $as in
  original | audio | video | mp3 | m4a | opus | flac | wav | aac | alac | vorbis | ogg | mp4 | mkv | webm | mov) ;;
  *) die "yt-dlp cannot produce --as $as; choose an audio or video result" ;;
  esac ;;
gallery-dl)
  case $as in
  original | jpg | png) ;;
  *) die "gallery-dl cannot produce --as $as; use original, jpg or png" ;;
  esac ;;
aria2c | yandex-disk | gdown | mdrs)
  [[ $as == file || $as == original ]] || die "$backend keeps the source file; use --as file or omit --as" ;;
spotdl)
  case $as in
  mp3 | flac | ogg | opus | m4a | wav) ;;
  *) die "spotdl supports --as mp3, flac, ogg, opus, m4a or wav" ;;
  esac ;;
esac

case $as in
audio | mp3 | m4a | opus | flac | wav | aac | alac | vorbis | ogg) kind=audio ;;
original | video | mp4 | mkv | webm | mov) kind=video ;;
jpg | png) kind=image ;;
file) kind='file' ;;
esac
case $as in
mp3 | m4a | opus | flac | wav | aac | alac | vorbis | ogg | mp4 | mkv | webm | mov | jpg | png) format=$as ;;
*) format='' ;;
esac

if [[ -n $browser ]]; then
  case $backend in
  aria2c | yandex-disk | spotdl) die "$backend cannot read a browser's cookie store; export it and pass --cookies FILE" ;;
  mdrs) die 'mdrs does not support --cookies-from-browser' ;;
  esac
  rest+=(--cookies-from-browser "$browser")
fi
if [[ -n $cookies ]]; then
  case $backend in
  aria2c | yandex-disk) rest+=(--load-cookies "$cookies") ;;
  spotdl) rest+=(--cookie-file "$cookies") ;;
  mdrs) die 'mdrs does not support --cookies' ;;
  *) rest+=(--cookies "$cookies") ;;
  esac
fi
if [[ $backend == gdown && ${#urls[@]} -ne 1 ]]; then
  die 'gdown accepts one URL per invocation'
fi

printf 'download: %s via %s\n' "$as" "$backend" >&2

# yt-dlp is the one backend Nix does not provide: it is the bootstrap-installed
# release binary, so that it can keep updating itself. A login shell has
# ~/.local/bin on PATH, but a desktop launcher's environment does not, so fall
# back to the path the bootstrap phase owns before giving up.
resolve_yt_dlp() {
  if command -v yt-dlp >/dev/null 2>&1; then
    printf 'yt-dlp'
  elif [[ -x "$HOME/.local/bin/yt-dlp" ]]; then
    printf '%s' "$HOME/.local/bin/yt-dlp"
  else
    die "yt-dlp is not installed; run './scripts/bootstrap.sh install yt-dlp'"
  fi
}

proxy=${PROXY:-}
declare -a command=()

yandex_curl() {
  env -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u http_proxy -u https_proxy -u all_proxy \
    curl -q --fail --silent --show-error --max-time 20 --proxy "$proxy" "$@"
}

# Stop at the share link so curl never fetches the Yandex landing page.
follow_yandex_redirects() {
  local url=$1 hops=0
  while ! is_yandex_link "$url"; do
    [[ $url == http://* || $url == https://* ]] ||
      die "expected an HTTP(S) link to Yandex.Disk: $1"
    ((hops < 8)) || die "too many redirects before Yandex.Disk: $1"
    hops=$((hops + 1))
    url=$(yandex_curl --proto '=http,https' --globoff --max-filesize 1048576 \
      --output /dev/null --write-out '%{redirect_url}' -- "$url") ||
      die "could not follow redirect to Yandex.Disk: $1"
    [[ -n $url ]] || die "link did not redirect to Yandex.Disk: $1"
  done
  printf '%s' "$url"
}

# The public-link resolution follows wldhx/yadisk-direct's approach:
# https://github.com/wldhx/yadisk-direct/blob/master/wldhx/yadisk_direct/main.py
# curl encodes the whole link as public_key; interpolation into the API URL
# would break links containing their own query string.
resolve_yandex_link() {
  local response href
  if ! response=$(yandex_curl --get --data-urlencode "public_key=${1/#http:/https:}" \
      'https://cloud-api.yandex.net/v1/disk/public/resources/download'); then
    die "could not resolve Yandex.Disk link: $1"
  fi
  if ! href=$(jq -er '.href | select(type == "string" and startswith("https://"))' <<<"$response"); then
    die "Yandex.Disk did not return a download URL for: $1"
  fi
  printf '%s' "$href"
}

if [[ $backend == aria2c || $backend == yandex-disk ]]; then
  yandex_link=0
  for index in "${!urls[@]}"; do
    url=${urls[index]}
    if [[ $backend == yandex-disk ]]; then
      url=$(follow_yandex_redirects "$url")
    fi
    if is_yandex_link "$url"; then
      urls[index]=$(resolve_yandex_link "$url")
      yandex_link=1
    fi
  done
fi
rest+=("${backend_options[@]}" "${urls[@]}")

case $backend in
yt-dlp)
  # Always --recode-video, never --remux-video: remuxing fails outright when
  # the target container does not support the codec, which is every VP9 or
  # Opus stream. Recoding is a no-op when the source already fits.
  command=("$(resolve_yt_dlp)" --proxy "$proxy")
  if [[ $kind == audio ]]; then
    command+=(-x)
    # yt-dlp has no 'ogg'; the Vorbis-in-Ogg it produces is spelled vorbis.
    [[ -n $format ]] && command+=(--audio-format "${format/#ogg/vorbis}")
    # Artwork goes in by default. WAV and raw AAC have nowhere to put it, and
    # yt-dlp reports a failed post-processor there rather than skipping it.
    # A later --no-embed-thumbnail among the backend options still wins.
    case $format in
    wav | aac) ;;
    *) command+=(--embed-thumbnail) ;;
    esac
  elif [[ -n $format ]]; then
    command+=(--recode-video "$format")
  fi
  ;;
gallery-dl)
  # An empty --proxy does not mean a direct connection here, unlike yt-dlp:
  # gallery-dl treats it as unset and reads the environment instead. Turning
  # that off is what actually makes PROXY= direct.
  # Save directly into the working directory. Backend options follow later,
  # so an explicit destination or directory layout still wins.
  command=(gallery-dl --proxy "$proxy" -D .)
  if ((slow)); then
    command+=(--sleep-request 2-4 --sleep 2-4)
  fi
  # Gallery videos use the yt-dlp Python API, which does not inherit its CLI's
  # ten fragment retries. Retry transient segment failures, and never publish
  # a video with missing segments. Keep partial files for a later resume.
  # Set individual keys so native raw-options and later overrides still work.
  command+=(-o downloader.ytdl.raw-options.fragment_retries=10
    -o downloader.ytdl.raw-options.skip_unavailable_fragments=false)
  [[ -n $proxy ]] || command+=(-o proxy-env=false)
  case $format in
  jpg) command+=(--exec "$(converter jpg 'png|webp|bmp|tif|tiff|avif|jxl|heic|heif')") ;;
  # Deliberately not from a lossy source: re-encoding one into a lossless
  # container yields a larger file and recovers nothing.
  png) command+=(--exec "$(converter png 'webp|avif|jxl|heic|heif')") ;;
  esac
  ;;
aria2c | yandex-disk)
  # aria2's own default is one connection per server, which would make it no
  # better than wget. Without force-sequential it also treats command-line URLs
  # as mirrors of one file rather than independent downloads. An empty
  # --all-proxy overrides a proxy, as documented.
  command=(aria2c --all-proxy "$proxy" -x8 -s8 --continue --force-sequential=true)
  # The resolved URL's path is opaque; use the server's suggested filename.
  if ((yandex_link)); then
    command+=(--content-disposition=true)
  fi
  ;;
spotdl)
  command=(spotdl)
  [[ -z $proxy ]] || command+=(--proxy "$proxy")
  [[ -z $format ]] || command+=(--format "$format")
  ;;
gdown)
  command=(gdown)
  [[ -z $proxy ]] || command+=(--proxy "$proxy")
  ;;
mdrs)
  command=(mdrs)
  # mdrs treats existing files as partial downloads, so default to a fresh directory.
  needs_destination=1
  for option in "${backend_options[@]}"; do
    case $option in
    --) break ;;
    --output | --output=* | -o* | -r*o* | --help | -h | --version | -V)
      needs_destination=0
      break ;;
    esac
  done
  if ((needs_destination)); then
    destination=$(mktemp -d -- ./mediafire.XXXXXXXX) || die 'could not create the MediaFire download directory'
    printf 'download: saving MediaFire files to %s\n' "$destination" >&2
    printf 'download: resume with the same links and -- -o %q -m 1 to reduce rate limiting\n' "$destination" >&2
    command+=(--output "$destination")
  fi
  ;;
esac

if [[ -n $proxy ]]; then
  # spotdl's --proxy covers only the audio download. Its lookups — Spotify
  # through spotapi, YouTube Music through ytmusicapi — read the environment
  # instead, and a desktop launcher's environment may carry no proxy at all,
  # so PROXY is handed to them there. Both lookups are region-blocked here.
  # mdrs also reads this environment for both its API requests and file transfers.
  if [[ $backend == spotdl || $backend == mdrs ]]; then
    exec env HTTP_PROXY="$proxy" HTTPS_PROXY="$proxy" \
      http_proxy="$proxy" https_proxy="$proxy" \
      "${command[@]}" ${rest[@]+"${rest[@]}"}
  fi
  exec "${command[@]}" ${rest[@]+"${rest[@]}"}
fi

# An empty PROXY promises a direct run. yt-dlp and aria2c honour an empty proxy
# option and gallery-dl is told to ignore the environment, but spotdl has no
# such spelling and reads these variables itself, as does the yt-dlp it drives.
exec env -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY \
  -u http_proxy -u https_proxy -u all_proxy \
  "${command[@]}" ${rest[@]+"${rest[@]}"}
