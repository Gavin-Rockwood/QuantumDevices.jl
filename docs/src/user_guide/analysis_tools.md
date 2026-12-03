# Analysis tools

Identify driven resonances or follow physical states across parameter changes.
Start with a [numerical model](models.md), an eigensystem sweep or a genuinely
periodic Hamiltonian, depending on the analysis below.

## Contents

| Physical question | Guide | Main entry points |
| --- | --- | --- |
| What are the periodic modes and driven resonance? | [Floquet and Stark shifts](floquet.md) | `get_floquet_basis`, `find_resonance`, `stark_shift` |
| Which state at the next sample continues this state? | [State tracking](tracking.md) | `track_states` |
| Which uncoupled occupations label a dressed state? | [Interaction-ramp labels](state_labeling.md) | `Recipe` dressing, `DressedStates` |

Floquet analysis requires periodic dynamics; a finite shaped pulse alone does
not establish periodicity. State tracking matches overlaps between samples;
energy order alone does not establish continuity. Interaction-ramp labeling
connects uncoupled occupations to the coupled model at one operating point.

Use [state identity and tracking](../explanations/state_tracking.md) for the
physical distinctions and changing-coordinate transports. Exact signatures live
in the [spectral tools](../reference/spectral_tools.md) and
[tracking](../reference/tracking.md) references.
