# Structured C-grid for the NACA 0012 (TMR sharp-TE definition) with an optional
# zero-thickness Gurney flap on the lower (pressure) side at the trailing edge.
# Writes a Fluent ASCII .msh file. No external tools needed (PowerShell + built-in C#).
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File make_mesh.ps1 -Level medium -Flap 0.02 -Out naca_med_h2.msh
#   -Level : coarse | medium | fine   (each level doubles cells in i and j); medfine = sqrt(2) finer than medium
#   -Flap  : flap height / chord (0 = clean airfoil). Nodes sit exactly at 0.01, 0.02, 0.03 c,
#            so every flap height uses the same grid as the clean case.
#   -Y1    : first cell height / chord (default depends on level)
#   -R     : far-field radius / chord (default 500, as on the NASA TMR grids)
param(
  [string]$Level = "medium",
  [double]$Flap = 0.0,
  [double]$Y1 = -1,
  [double]$R = 500,
  [string]$Out = "naca.msh",
  [string]$Anchors = "0.01,0.02,0.03",  # flap heights / chord that get an exact grid node
  [double]$Camber = 0,                   # NACA 4-digit max camber m (0.04 for NACA 4412); 0 = NACA 0012
  [double]$CamberPos = 0.4               # position p of max camber (0.4 for NACA 4412)
)

$src = @"
using System;
using System.IO;
using System.Text;
using System.Globalization;
using System.Collections.Generic;

public static class CGrid
{
    static double Yt(double x)
    {
        return 0.594689181 * (0.298222773 * Math.Sqrt(x) - 0.127125232 * x - 0.357907906 * x * x
               + 0.291984971 * x * x * x - 0.105174606 * x * x * x * x);
    }

    // NACA 4-digit mean line (m = max camber, p = its position; m = 0 gives the symmetric NACA 0012)
    public static double Cm = 0, Cp = 0.4;
    static void Surf(double x, bool upper, out double xs, out double ys)
    {
        double yc = 0, dyc = 0;
        if (Cm > 0)
        {
            if (x < Cp) { yc = Cm / (Cp * Cp) * (2 * Cp * x - x * x); dyc = 2 * Cm / (Cp * Cp) * (Cp - x); }
            else { yc = Cm / ((1 - Cp) * (1 - Cp)) * (1 - 2 * Cp + 2 * Cp * x - x * x); dyc = 2 * Cm / ((1 - Cp) * (1 - Cp)) * (Cp - x); }
        }
        double th = Math.Atan(dyc), yt = Yt(x);
        if (upper) { xs = x - yt * Math.Sin(th); ys = yc + yt * Math.Cos(th); }
        else { xs = x + yt * Math.Sin(th); ys = yc - yt * Math.Cos(th); }
    }

    // geometric series of n intervals, first d0, total L -> growth ratio
    static double Ratio(double d0, double L, int n)
    {
        double lo = 1.0000001, hi = 2.0;
        for (int it = 0; it < 200; it++)
        {
            double r = 0.5 * (lo + hi);
            double s = d0 * (Math.Pow(r, n) - 1) / (r - 1);
            if (s > L) hi = r; else lo = r;
        }
        return 0.5 * (lo + hi);
    }

    public static string Build(int nSide, int nWake, int nJ, double y1, double R, double flap, string path, double[] anc)
    {
        var inv = CultureInfo.InvariantCulture;
        int nAf = 2 * nSide;
        int NI = 2 * nWake + nAf;           // number of cells in i
        int iTEl = nWake, iTEu = nWake + nAf;

        // ---------- j = 0 curve (wake lower -> airfoil -> wake upper) ----------
        var bx = new double[NI + 1]; var by = new double[NI + 1];
        var nx = new double[NI + 1]; var ny = new double[NI + 1];
        // airfoil, cosine clustering at LE and TE
        var xs = new double[nSide + 1];
        for (int k = 0; k <= nSide; k++) xs[k] = 0.5 * (1 - Math.Cos(Math.PI * k / nSide));
        for (int k = 0; k <= nSide; k++)
        {
            double x = xs[nSide - k];           // lower: TE -> LE
            double xl, yl, xu2, yu2;
            Surf(x, false, out xl, out yl);
            bx[iTEl + k] = xl; by[iTEl + k] = yl;
            double xu = xs[k];                  // upper: LE -> TE
            Surf(xu, true, out xu2, out yu2);
            bx[iTEl + nSide + k] = xu2; by[iTEl + nSide + k] = yu2;
        }
        // wake, geometric from the TE surface spacing
        double dTE = 1.0 - xs[nSide - 1];
        double rw = Ratio(dTE, R, nWake);
        double xw = 1.0, dw = dTE;
        var wx = new double[nWake + 1]; wx[0] = 1.0;
        for (int k = 1; k <= nWake; k++) { xw += dw; dw *= rw; wx[k] = xw; }
        wx[nWake] = 1.0 + R;
        for (int k = 0; k <= nWake; k++)
        {
            bx[iTEl - k] = wx[k]; by[iTEl - k] = 0;
            bx[iTEu + k] = wx[k]; by[iTEu + k] = 0;
        }
        // outward normals (left of the i direction; path runs clockwise)
        for (int i = 0; i <= NI; i++)
        {
            int a = Math.Max(i - 1, 0), b = Math.Min(i + 1, NI);
            double tx = bx[b] - bx[a], ty = by[b] - by[a];
            double l = Math.Sqrt(tx * tx + ty * ty);
            nx[i] = -ty / l; ny[i] = tx / l;
        }
        for (int i = 0; i <= iTEl; i++) { nx[i] = 0; ny[i] = -1; }
        for (int i = iTEu; i <= NI; i++) { nx[i] = 0; ny[i] = 1; }
        { double th0 = Cm > 0 ? Math.Atan(2 * Cm / Cp) : 0.0; nx[iTEl + nSide] = -Math.Cos(th0); ny[iTEl + nSide] = -Math.Sin(th0); }   // leading edge: along the mean line (= -x for NACA 0012)
        // near the TE, turn the airfoil normals smoothly to the vertical so the grid
        // lines do not converge onto the vertical TE / flap line
        double xb = Cm > 0 ? 0.5 : 0.8;   // cambered sections: start turning the normals earlier (the aft upper surface slopes down)
        for (int i = iTEl + 1; i < iTEu; i++)
        {
            if (bx[i] <= xb) continue;
            double wgt = Math.Pow((bx[i] - xb) / (1 - xb), 2);
            double vy = (i < iTEl + nSide) ? -1.0 : 1.0;
            double ux = (1 - wgt) * nx[i], uy = (1 - wgt) * ny[i] + wgt * vy;
            double l = Math.Sqrt(ux * ux + uy * uy);
            nx[i] = ux / l; ny[i] = uy / l;
        }

        // ---------- outer boundary ----------
        var ox = new double[NI + 1]; var oy = new double[NI + 1];
        for (int i = 0; i <= iTEl; i++) { ox[i] = bx[i]; oy[i] = -R; }
        for (int i = iTEu; i <= NI; i++) { ox[i] = bx[i]; oy[i] = R; }
        var arc = new double[nAf + 1];
        for (int k = 1; k <= nAf; k++)
        {
            double dx = bx[iTEl + k] - bx[iTEl + k - 1], dy = by[iTEl + k] - by[iTEl + k - 1];
            arc[k] = arc[k - 1] + Math.Sqrt(dx * dx + dy * dy);
        }
        for (int k = 0; k <= nAf; k++)
        {
            double th = -0.5 * Math.PI - Math.PI * arc[k] / arc[nAf];
            ox[iTEl + k] = 1.0 + R * Math.Cos(th); oy[iTEl + k] = R * Math.Sin(th);
        }

        // ---------- normal distribution (distance along the TE line, 0..R) ----------
        var s = new double[nJ + 1];
        double rj = Ratio(y1, R, nJ);
        double d = y1; s[0] = 0;
        for (int j = 1; j <= nJ; j++) { s[j] = s[j - 1] + d; d *= rj; }
        s[nJ] = R;
        // move the nearest nodes exactly onto 0.01, 0.02, 0.03 c (piecewise-linear remap)
        var aj = new int[anc.Length];
        for (int a = 0; a < anc.Length; a++)
        {
            int best = 1; double bd = 1e9;
            for (int j = 1; j < nJ; j++) { double e = Math.Abs(s[j] - anc[a]); if (e < bd) { bd = e; best = j; } }
            aj[a] = best;
        }
        var sNew = (double[])s.Clone();
        int nA = anc.Length;
        var jA = new int[nA + 2]; var vA = new double[nA + 2];
        jA[0] = 0; vA[0] = 0; jA[nA + 1] = nJ; vA[nA + 1] = R;
        for (int a = 0; a < nA; a++) { jA[a + 1] = aj[a]; vA[a + 1] = anc[a]; }
        for (int seg = 0; seg <= nA; seg++)
        {
            int j0 = jA[seg], j1 = jA[seg + 1];
            if (j1 <= j0) throw new Exception("anchor nodes collide; refine the normal grid");
            for (int j = j0; j <= j1; j++)
                sNew[j] = vA[seg] + (s[j] - s[j0]) / (s[j1] - s[j0]) * (vA[seg + 1] - vA[seg]);
        }
        s = sNew;
        int jFlap = 0;
        if (flap > 0)
        {
            jFlap = -1;
            for (int a = 0; a < anc.Length; a++) if (Math.Abs(flap - anc[a]) < 1e-9) jFlap = aj[a];
            if (jFlap < 0) throw new Exception("flap height must be one of the anchor heights");
        }

        // ---------- interior nodes: cubic Hermite from wall (normal) to outer point ----------
        // wall tangent = ALPHA*D*n. On the straight TE line the distance is
        // R*f(t), f(t) = a t + (2-2a) t^2 + (a-1) t^3, so t is found by inverting f.
        double ALPHA = 0.1;
        var tj = new double[nJ + 1];
        for (int j = 0; j <= nJ; j++)
        {
            double target = s[j] / R, lo = 0, hi = 1;
            for (int it = 0; it < 100; it++)
            {
                double m = 0.5 * (lo + hi);
                double fm = ALPHA * m + (2 - 2 * ALPHA) * m * m + (ALPHA - 1) * m * m * m;
                if (fm > target) hi = m; else lo = m;
            }
            tj[j] = 0.5 * (lo + hi);
        }
        tj[0] = 0; tj[nJ] = 1;
        var X = new double[NI + 1, nJ + 1]; var Y = new double[NI + 1, nJ + 1];
        for (int i = 0; i <= NI; i++)
        {
            double px = bx[i], py = by[i], qx = ox[i], qy = oy[i];
            double D = Math.Sqrt((qx - px) * (qx - px) + (qy - py) * (qy - py));
            double t0x = nx[i] * D * ALPHA, t0y = ny[i] * D * ALPHA, t1x = qx - px, t1y = qy - py;
            for (int j = 0; j <= nJ; j++)
            {
                double t = tj[j], t2 = t * t, t3 = t2 * t;
                double h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t, h01 = -2 * t3 + 3 * t2, h11 = t3 - t2;
                X[i, j] = h00 * px + h10 * t0x + h01 * qx + h11 * t1x;
                Y[i, j] = h00 * py + h10 * t0y + h01 * qy + h11 * t1y;
            }
        }

        // ---------- node numbering (wake-cut nodes shared) ----------
        var id = new int[NI + 1, nJ + 1];
        int nn = 0;
        var NXs = new List<double>(); var NYs = new List<double>();
        for (int j = 0; j <= nJ; j++)
            for (int i = 0; i <= NI; i++)
            {
                if (j == 0 && i > iTEu - 0 && i <= NI) { id[i, j] = id[NI - i, 0]; continue; }
                if (j == 0 && i == iTEu) { id[i, j] = id[iTEl, 0]; continue; }
                id[i, j] = ++nn; NXs.Add(X[i, j]); NYs.Add(Y[i, j]);
            }
        Func<int, int, int> cid = (i, j) => j * NI + i + 1;
        int nCells = NI * nJ;

        // cell centroids + area check
        var cx = new double[nCells + 1]; var cy = new double[nCells + 1];
        int bad = 0; double minA = 1e30;
        for (int j = 0; j < nJ; j++)
            for (int i = 0; i < NI; i++)
            {
                double x1 = X[i, j], y1_ = Y[i, j], x2 = X[i + 1, j], y2 = Y[i + 1, j];
                double x3 = X[i + 1, j + 1], y3 = Y[i + 1, j + 1], x4 = X[i, j + 1], y4 = Y[i, j + 1];
                double A = 0.5 * ((x1 * y2 - x2 * y1_) + (x2 * y3 - x3 * y2) + (x3 * y4 - x4 * y3) + (x4 * y1_ - x1 * y4));
                int c = cid(i, j);
                cx[c] = 0.25 * (x1 + x2 + x3 + x4); cy[c] = 0.25 * (y1_ + y2 + y3 + y4);
                if (Math.Abs(A) < minA) minA = Math.Abs(A);
                // orientation along the j=0 row is reversed in the upper half, so check sign per cell
                if (A == 0) bad++;
            }
        // sign consistency: every cell must have the same orientation
        int pos = 0, neg = 0;
        for (int j = 0; j < nJ; j++)
            for (int i = 0; i < NI; i++)
            {
                double x1 = X[i, j], y1_ = Y[i, j], x2 = X[i + 1, j], y2 = Y[i + 1, j];
                double x3 = X[i + 1, j + 1], y3 = Y[i + 1, j + 1], x4 = X[i, j + 1], y4 = Y[i, j + 1];
                double A = (x1 * y2 - x2 * y1_) + (x2 * y3 - x3 * y2) + (x3 * y4 - x4 * y3) + (x4 * y1_ - x1 * y4);
                if (A > 0) pos++; else { neg++; if (neg <= 6) Console.WriteLine("neg cell i=" + i + " j=" + j + " x=" + x1.ToString("G4", inv) + " y=" + y1_.ToString("G4", inv)); }
            }

        // ---------- faces ----------
        var zInt = new StringBuilder(); var zWall = new StringBuilder();
        var zFar = new StringBuilder(); var zFlap = new StringBuilder();
        int nInt = 0, nWall = 0, nFar = 0, nFlap = 0;
        // c0 must lie on the left of n0->n1 (checked with Fluent /mesh/check)
        Action<StringBuilder, int, int, int, int> add = (sb, a, b, c0, c1) =>
        {
            double ax = NXs[a - 1], ay = NYs[a - 1], bx2 = NXs[b - 1], by2 = NYs[b - 1];
            double cr = (bx2 - ax) * (cy[c0] - ay) - (by2 - ay) * (cx[c0] - ax);
            if (cr < 0) { int tmp = a; a = b; b = tmp; }   // c0 was on the right: flip
            sb.Append(a.ToString("x")).Append(' ').Append(b.ToString("x")).Append(' ')
              .Append(c0.ToString("x")).Append(' ').Append(c1.ToString("x")).Append('\n');
        };
        // i-faces (along j lines)
        for (int j = 0; j < nJ; j++)
            for (int i = 0; i <= NI; i++)
            {
                int a = id[i, j], b = id[i, j + 1];
                if (i == 0 || i == NI) { add(zFar, a, b, cid(i == 0 ? 0 : NI - 1, j), 0); nFar++; }
                else if (flap > 0 && i == iTEl && j < jFlap) { add(zFlap, a, b, cid(i - 1, j), cid(i, j)); nFlap++; }
                else { add(zInt, a, b, cid(i - 1, j), cid(i, j)); nInt++; }
            }
        // j-faces (along i lines)
        for (int j = 0; j <= nJ; j++)
            for (int i = 0; i < NI; i++)
            {
                int a = id[i, j], b = id[i + 1, j];
                if (j == nJ) { add(zFar, a, b, cid(i, nJ - 1), 0); nFar++; }
                else if (j == 0)
                {
                    if (i >= iTEl && i < iTEu) { add(zWall, a, b, cid(i, 0), 0); nWall++; }
                    else if (i < iTEl) { add(zInt, a, b, cid(i, 0), cid(NI - 1 - i, 0)); nInt++; }
                    // upper wake j=0 faces are the same faces as the lower ones: skip
                }
                else { add(zInt, a, b, cid(i, j - 1), cid(i, j)); nInt++; }
            }

        // ---------- write .msh ----------
        int nFaces = nInt + nWall + nFar + nFlap;
        using (var w = new StreamWriter(path, false, new UTF8Encoding(false)))
        {
            w.NewLine = "\n";
            w.WriteLine("(0 \"NACA0012 C-grid, Gurney h/c=" + flap.ToString(inv) + ", y1=" + y1.ToString("E3", inv) + ", R=" + R.ToString(inv) + "\")");
            w.WriteLine("(2 2)");
            w.WriteLine("(10 (0 1 " + nn.ToString("x") + " 0 2))");
            w.WriteLine("(10 (1 1 " + nn.ToString("x") + " 1 2)(");
            for (int k = 0; k < nn; k++)
                w.WriteLine(NXs[k].ToString("R", inv) + " " + NYs[k].ToString("R", inv));
            w.WriteLine("))");
            w.WriteLine("(12 (0 1 " + nCells.ToString("x") + " 0))");
            w.WriteLine("(12 (2 1 " + nCells.ToString("x") + " 1 3))");
            w.WriteLine("(13 (0 1 " + nFaces.ToString("x") + " 0))");
            int f = 1;
            Action<int, int, int, StringBuilder> zone = (zid, bc, cnt, sb) =>
            {
                if (cnt == 0) return;
                w.WriteLine("(13 (" + zid.ToString("x") + " " + f.ToString("x") + " " + (f + cnt - 1).ToString("x") + " " + bc.ToString("x") + " 2)(");
                w.Write(sb.ToString());
                w.WriteLine("))");
                f += cnt;
            };
            zone(3, 2, nInt, zInt);
            zone(4, 3, nWall, zWall);
            zone(5, 9, nFar, zFar);
            zone(6, 3, nFlap, zFlap);
            w.WriteLine("(45 (2 fluid fluid)())");
            w.WriteLine("(45 (3 interior interior-fluid)())");
            w.WriteLine("(45 (4 wall airfoil)())");
            w.WriteLine("(45 (5 pressure-far-field farfield)())");
            if (nFlap > 0) w.WriteLine("(45 (6 wall gurney)())");
        }
        return string.Format(inv,
            "cells={0} nodes={1} faces={2} (wall {3}, far {4}, flap {5}) | i-cells={6} j-cells={7} | y1={8:E2} rj={9:F4} rw={10:F4} dTE={11:E2} | jFlap={12} (s={13}) | orient +{14}/-{15} minArea={16:E2} | anchors j={17}",
            nCells, nn, nFaces, nWall, nFar, nFlap, NI, nJ, y1, rj, rw, dTE, jFlap, jFlap > 0 ? s[jFlap] : 0, pos, neg, minA, string.Join(",", aj));
    }
}
"@

if (-not ("CGrid" -as [type])) { Add-Type -TypeDefinition $src -Language CSharp }

switch ($Level) {
  "coarse" { $nS = 128; $nW = 64;  $nJ = 96;  $y = 4e-6 }
  "medium" { $nS = 256; $nW = 128; $nJ = 192; $y = 2e-6 }
  "fine"   { $nS = 512; $nW = 256; $nJ = 384; $y = 1e-6 }
  "medfine" { $nS = 362; $nW = 181; $nJ = 272; $y = 1.41e-6 }   # r = sqrt(2) above medium (added 1 Dec 2026: the fine grid would not converge)
  default  { throw "Level must be coarse, medium or fine" }
}
if ($Y1 -gt 0) { $y = $Y1 }
$full = [IO.Path]::GetFullPath($Out)
$anc = [double[]]($Anchors -split "," | ForEach-Object { [double]::Parse($_, [Globalization.CultureInfo]::InvariantCulture) })
[CGrid]::Cm = $Camber; [CGrid]::Cp = $CamberPos
$info = [CGrid]::Build($nS, $nW, $nJ, $y, $R, $Flap, $full, $anc)
"$Out : $info"


