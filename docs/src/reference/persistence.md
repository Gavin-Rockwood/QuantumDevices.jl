# Persistence

Use [save/load](../user_guide/persistence.md) for bundles and
[gate ownership](../user_guide/gate_ownership.md) for registration and detachment.

## Bundle files and codecs

```@docs
save
load
save_device
load_device
save_pulse
load_pulse
register_io_codec!
```

`save(map::AbstractControlMap; path=pwd(), name=map.name, overwrite=false,
code_sources=Dict(), native_checkpoint=false)` writes a standalone control-map
bundle; `load(folder)` restores it. Sampled and polynomial responses need no user
code. Custom callables require a registered codec; source-dependent loading also
requires `allow_code=true`. Older affine/tabulated saved records are translated
to `ControlMap` on load, with strict declared bounds.

## Working gates and captured artifacts

```@docs
add_gate!
detach
replace_gate!
move_gate!
get_gate
attach_artifact!
```

For the bundle layout and portability requirements, see the
[persistence guide](../user_guide/persistence.md).
