# julia-sysimages

Build Julia system images on GitHub's runners, one for each garbage collector.

- `stock`: Julia's own collector.
- `mmtk-stickyimmix`: Julia built with [MMTk](https://www.mmtk.io) and its generational plan StickyImmix.

Both use branch `main-1.14` of [ParadaCarleton/julia](https://github.com/ParadaCarleton/julia), at the commit in `.github/workflows/images.yml`.

## Use an image

An image loads only in the Julia build it was made with. Each run publishes both, as `sysimage-NAME` and `julia-NAME`.

```sh
gh run download RUN --repo ParadaCarleton/julia-sysimages --name sysimage-stock --name julia-stock
```

## Change the packages

`image/` lists the packages. `plan.jl` writes it from a project; its first lines show the command.
