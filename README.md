# Changelog-Generator

Two zero-dependency bash CLIs that generate `CHANGELOG.md` from git history alone. No config file, no dependency, no API key - just `git` and `bash`.

- **`changelog-rebuild-custom`** - a flat, chronological commit list grouped by tag. Fast, simple, no opinion about categories.
- **`changelog-rebuild-semver`** - a strict [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) + [SemVer](https://semver.org/) rebuild: every commit is sorted into `Added` / `Changed` / `Deprecated` / `Removed` / `Fixed` / `Security`, versions are dated, and a reference-link section is appended - matching the format of Keep a Changelog's own reference `CHANGELOG.md` almost line for line.

Both tools take exactly one argument: the path to the `CHANGELOG.md` you want to (re)write.

```bash
changelog-rebuild-custom  /path/to/your/repo/CHANGELOG.md
changelog-rebuild-semver  /path/to/your/repo/CHANGELOG.md
```

That's it. The repo, its remote, and its tags are all auto-detected from that one path.

## Install

```bash
git clone https://github.com/padcmoi/Changelog-Generator.git
cd Changelog-Generator
./install.sh                # installs both tools to /usr/local/bin (sudo only if needed)
./install.sh ~/.local/bin   # or pick any directory on your PATH
```

`install.sh` copies both scripts to the target directory and `chmod 755`'s them. It only shells out to `sudo` if the target directory isn't writable by your user - if you install into somewhere already yours (`~/.local/bin`, a venv, etc.) it never asks for a password.

## Usage

```
changelog-rebuild-custom [options] <path/to/CHANGELOG.md>
changelog-rebuild-semver [options] <path/to/CHANGELOG.md>

Options:
  --dry-run              print the result to stdout instead of writing the file
  --base-url URL         override the detected repo web URL (e.g. https://github.com/org/repo)
  --commit-path PATH     override the commit path segment (default: /-/commit/ for gitlab hosts, /commit/ otherwise)
  -h, --help             show this help
```

Always try `--dry-run` first - it runs the exact same logic and prints to stdout instead of touching your file.

```bash
changelog-rebuild-semver --dry-run ~/code/my-app/CHANGELOG.md | less
```

## How it works internally

### 1. Repo auto-detection from the changelog's own path

You never tell the tool which repo to use - it derives everything from the single path you give it:

```bash
target_dir=$(cd "$(dirname "$target")" && pwd)
repo_root=$(git -C "$target_dir" rev-parse --show-toplevel)
```

`git rev-parse --show-toplevel` walks up from the changelog's directory until it finds the repo root. If the path isn't inside a git repo at all, the tool fails fast with a clear error instead of guessing.

### 2. The "git remote -v" story

To build clickable commit/compare links, the tool needs the repo's web URL (`https://github.com/org/repo`, `https://gitlab.example.com/group/repo`, ...). You'd normally get that by eyeballing `git remote -v`:

```
origin  git@github.com:org/repo.git (fetch)
origin  git@github.com:org/repo.git (push)
```

Parsing that text (two lines, a trailing `(fetch)`/`(push)`, awk/grep gymnastics) is exactly the kind of thing that quietly breaks on some git version or remote naming scheme. So instead the tool does the same lookup as two separate, structured git calls:

```bash
remote_name=$(git -C "$repo_root" remote | head -1)        # e.g. "origin"
remote_url=$(git -C "$repo_root" remote get-url "$remote_name")   # the raw URL, nothing else
```

`git remote` lists just the remote _names_ (one per line, no URLs, no `(fetch)`/`(push)` noise). `git remote get-url <name>` then returns that remote's URL as a single clean string - no parsing required. The result is the same information `git remote -v` shows you, fetched the boring, script-safe way. The first configured remote is used; if the repo has none, the tool stops with an explicit error rather than falling back to something arbitrary.

That raw URL can be SSH (`git@github.com:org/repo.git`) or HTTPS (`https://github.com/org/repo.git`) depending on how the repo was cloned. It gets normalized to a plain HTTPS web URL:

```bash
base_url="${remote_url%.git}"
if [[ "$base_url" =~ ^git@([^:]+):(.+)$ ]]; then
    base_url="https://${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
elif [[ "$base_url" =~ ^ssh://git@([^/]+)/(.+)$ ]]; then
    base_url="https://${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
fi
```

### 3. GitHub vs GitLab

The hostname extracted from that URL decides the path convention used for commit/compare/tag links, since GitLab inserts a `/-/` segment that GitHub (and most others) don't:

|                                      | commit            | compare                | tag                   |
| ------------------------------------ | ----------------- | ---------------------- | --------------------- |
| GitLab (`*gitlab*` in host)          | `/-/commit/<sha>` | `/-/compare/<a>...<b>` | `/-/tags/<tag>`       |
| Everything else (GitHub, Gitea, ...) | `/commit/<sha>`   | `/compare/<a>...<b>`   | `/releases/tag/<tag>` |

Both `--base-url` and `--commit-path` let you override the auto-detected values if your host doesn't fit either bucket.

### 4. Tag detection and ordering

Tags are matched against `^v?[0-9]+\.[0-9]+\.[0-9]+$` - so both `1.2.3` and `v1.2.3` count, everything else (backup tags, pre-release suffixes, arbitrary labels) is ignored as a version boundary. Because a repo can mix both styles over its lifetime, tags aren't sorted with git's own `--sort=-v:refname` (which does _not_ interleave `v1.2.0` and `1.3.0` correctly) - instead the leading `v` is stripped for comparison only, sorted numerically, and the _original_ ref name is kept for every git operation (commit ranges, compare links) so nothing breaks even on a repo that renamed its tagging convention halfway through.

### 5. Slicing commits per version

Once tags are ordered newest-first, each version's commits are just the range between it and the next-older tag:

```bash
range="${older_tag}..${newer_tag}"
```

Everything after the newest tag (or the entire history, if there's no tag yet) becomes `[Unreleased]`.

### 6. `changelog-rebuild-semver`'s categorization

Each commit subject is parsed against the [Conventional Commits](https://www.conventionalcommits.org/) shape `type(scope): subject`:

- `feat` -> **Added**, `fix` -> **Fixed**, everything else (`chore`, `ci`, `docs`, `refactor`, `test`, `style`, no type at all, ...) -> **Changed** - Keep a Changelog only defines six buckets, so anything that isn't a feature or a bugfix falls into the generic one, exactly as the spec intends.
- Keyword overrides run first and win regardless of type: `security` / `vulnerab` / `cve-\d` -> **Security**, `deprecat*` -> **Deprecated**, a `feat` whose subject mentions `remove`/`drop` -> **Removed**.
- The `type(scope):` prefix is stripped from the displayed line - the category heading already carries that information. `scope`, if present, is kept as a trailing `_(scope)_` tag so it reads as metadata, not as part of the sentence describing what changed.

### 7. Dates and reference links

Each tagged version is dated with the tag's own dereferenced commit date (`"${tag}^{commit}"`, which works for both lightweight and annotated tags), formatted `YYYY-MM-DD` per the spec. A trailing reference-link block (`[unreleased]: .../compare/latest...HEAD`, `[1.2.3]: .../compare/1.2.2...1.2.3`, and a `/releases/tag/` link for the oldest tag which has no predecessor to diff against) is appended, so every bracketed version heading in the rendered markdown becomes a clickable link - mirroring Keep a Changelog's own `CHANGELOG.md` convention.

## License

See [LICENSE](LICENSE).
