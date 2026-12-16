# Shared Mac git (`oleh` + `Apple`)

Checkout: `/Users/Shared/dev/ps4-linux-pro`  
Remote: `git@github.com:Boobuh/ps4-linux-pro.git`

## Git identity (both users)

- `user.name` = **Boobuh**
- `user.email` = `23300120+Boobuh@users.noreply.github.com`

Set globally per user (`~/.gitconfig`) and in this repo’s `.git/config`.

## Dubious ownership (`oleh` on Apple-owned tree)

Git trusts the repo via `safe.directory` in each user’s `~/.gitconfig`.

## Shared file ownership (recommended once, admin)

So both users can edit without `safe.directory` only:

```bash
sudo /Users/Shared/IT/fix-ps4-linux-pro-shared-access.sh
```

Sets `oleh:staff`, group-writable + setgid, ACLs for `Apple`.

## SSH (GitHub Boobuh)

Both users need `Host github.com` → `~/.ssh/id_ed25519` in `~/.ssh/config`.

Test: `ssh -T git@github.com` → `Hi Boobuh!`