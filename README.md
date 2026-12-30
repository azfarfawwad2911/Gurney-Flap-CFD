# Gurney flap lift increment and boundary-layer scaling

Code and figures for the preprint *Gurney Flap Lift Increment and Boundary-Layer Scaling: RANS on a NACA 0012 and a Pre-registered Test on a NACA 4412* ([doi:10.5281/zenodo.25782467](https://doi.org/10.5281/zenodo.25782467)). The preprint is not peer reviewed.

## Motivation and problem
Gurney flap height is usually scaled by chord. An older suggestion scales it by the trailing-edge boundary-layer thickness δ99. The question here is which one predicts the lift increment across Reynolds number.

## Method
- Two-dimensional steady RANS in Ansys Fluent 2026 R1; Spalart–Allmaras for the main test, SST and transition SST for comparison.
- NACA 0012 runs suggested a hypothesis, which was written down before the NACA 4412 flap results were analysed. The record was kept by the author, not in a public registry.
- Test: leave one Reynolds number out, compare prediction error of h/c and h/δ99.

## Governing relations
    ΔCl = Cl(h) − Cl(0)
    ln ΔCl = a + n ln x,          x = h/c or h/δ99
    D = RMSE(h/δ99) − RMSE(h/c)   (bootstrap, 2000 resamples)

## Boundary conditions
Pressure far field 500 chords away, M = 0.15, 300 K, 101 325 Pa, chord 1 m; no-slip on aerofoil and both flap faces; zero-thickness flap on the pressure side.

## Mesh
Structured C-grid written by `mesh/make_mesh.ps1`. Coarse 36 864, medium 147 456 (main results), medium-fine 295 392 cells. The 589 824-cell grid did not converge.

## Validation
Clean NACA 0012, Re = 6e6, 10°: Cl = 1.0895 (SA), 0.13 % below the NASA TMR CFL3D value of 1.0909.

The figure is a second check: clean and flapped NACA 0012 at Re = 2.11e6 against the experiments of Li et al. (2003).

![Comparison with Li et al.](figures/validation_naca0012.png)

## Results
Large flaps (h/δ99 ≥ 0.5): chord scaling predicted better in every testable regime. Small flaps: δ99 scaling was better at 0°, with no clear difference at 8°; 4° could not be tested.

![NACA 4412](figures/naca4412_scaling.png)

## Limitations
Fully turbulent, two-dimensional, zero-thickness flap. Some low-Reynolds cases failed the convergence rule. Small-flap support depends on the 0.5 threshold.

## Reproducing
    powershell -ExecutionPolicy Bypass -File mesh\make_mesh.ps1 -Level medium -Flap 0.02 -Out naca_med_h2.msh
`scripts/run_fluent.ps1` runs a Fluent journal with a time limit (set `-Fluent` to your install path). This repository holds the mesh generator, run helper and figures. It does not contain the journals, case list or post-processing, so it does not reproduce every number on its own. Data are available from the author on request.

## Figures
The validation figures plot digitised published data (Li et al. 2003; NACA Report 824) for comparison; the original data belong to their sources.

## References
- Liebeck, R. H. (1978). Design of subsonic airfoils for high lift.
- Giguère, P., Dumas, G., Lemay, J. (1997). AIAA Journal 35(12). doi:10.2514/2.49
- Li, Y., Wang, J., Zhang, P. (2003). Acta Aeronautica et Astronautica Sinica 24(2).
- Griffin, K. P., Fu, L., Moin, P. (2021). Boundary-layer thickness in nonequilibrium flows.

## Author and use
Muhammad Azfar Fawwad, NED University. [ORCID](https://orcid.org/0009-0003-3320-2215). AI tools assisted with writing and code, as disclosed in the preprint. No open-source licence is granted yet; please ask before reuse.
