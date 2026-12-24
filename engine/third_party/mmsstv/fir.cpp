// Copyright+LGPL

//-----------------------------------------------------------------------------------------------------------------------------------------------
// Copyright 2000-2013 Makoto Mori, Nobuyuki Oba
//-----------------------------------------------------------------------------------------------------------------------------------------------
// This file is part of MMSSTV.

// MMSSTV is free software: you can redistribute it and/or modify it under the
// terms of the GNU Lesser General Public License as published by the Free
// Software Foundation, either version 3 of the License, or (at your option) any
// later version.

// MMSSTV is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE.  See the GNU Lesser General Public License for more
// details.

// You should have received a copy of the GNU Lesser General Public License
// along with MMTTY.  If not, see <http://www.gnu.org/licenses/>.
//-----------------------------------------------------------------------------------------------------------------------------------------------

//---------------------------------------------------------------------------

#include "fir.h"

#include <math.h>

//-------------------------------------------------
// ＦＩＲフィルタのたたき込み演算
double __fastcall DoFIR(double *hp, double *zp, double d, int tap) {
  memmove(zp, &zp[1], sizeof(double) * tap);
  zp[tap] = d;
  d = 0.0;
  for (int i = 0; i <= tap; i++, hp++, zp++) {
    d += (*zp) * (*hp);
  }
  return d;
}
//---------------------------------------------------------------------------
CIIRTANK::CIIRTANK() {
  b1 = b2 = a0 = z1 = z2 = 0;
  SetFreq(2000.0, SampFreq, 50.0);
}
//---------------------------------------------------------------------------
void CIIRTANK::SetFreq(double f, double smp, double bw) {
  double lb1, lb2, la0;
  lb1 = 2 * exp(-PI * bw / smp) * cos(2 * PI * f / smp);
  lb2 = -exp(-2 * PI * bw / smp);
  if (bw) {
#if 0
		const double _gt[]={18.0, 26.0, 20.0, 20.0};
		la0 = sin(2 * PI * f/smp) / (_gt[SampType] * 50 / bw);
#else
    la0 = sin(2 * PI * f / smp) / ((smp / 6.0) / bw);
#endif
  } else {
    la0 = sin(2 * PI * f / smp);
  }
  b1 = lb1;
  b2 = lb2;
  a0 = la0;
}
//---------------------------------------------------------------------------
double CIIRTANK::Do(double d) {
  d *= a0;
  d += (z1 * b1);
  d += (z2 * b2);
  z2 = z1;
  if (fabs(d) < 1e-37) d = 0.0;
  z1 = d;
  return d;
}
//---------------------------------------------------------------------------
static double I0(double x) {
  double sum, xj;
  int j;

  sum = 1.0;
  xj = 1.0;
  j = 1;
  while (1) {
    xj *= ((0.5 * x) / (double)j);
    sum += (xj * xj);
    j++;
    if (((0.00000001 * sum) - (xj * xj)) > 0) break;
  }
  return (sum);
}

/*
====================================================
        ＦＩＲフィルタの設計
====================================================
*/
void MakeFilter(double *HP, int tap, int type, double fs, double fcl,
                double fch, double att, double gain) {
  FIR fir;

  fir.typ = type;
  fir.n = tap;
  fir.fs = fs;
  fir.fcl = fcl;
  fir.fch = fch;
  fir.att = att;
  fir.gain = gain;
  MakeFilter(HP, &fir);
}

void MakeFilter(double *HP, FIR *fp) {
  int j, m;
  double alpha, win, fm, w0, sum;
  double *hp;

  if (fp->typ == ffHPF) {
    fp->fc = 0.5 * fp->fs - fp->fcl;
  } else if (fp->typ != ffLPF) {
    fp->fc = (fp->fch - fp->fcl) / 2.0;
  } else {
    fp->fc = fp->fcl;
  }
  if (fp->att >= 50.0) {
    alpha = 0.1102 * (fp->att - 8.7);
  } else if (fp->att >= 21) {
    alpha = (0.5842 * pow(fp->att - 21.0, 0.4)) + (0.07886 * (fp->att - 21.0));
  } else {
    alpha = 0.0;
  }

  hp = fp->hp;
  sum = PI * 2.0 * fp->fc / fp->fs;
  if (fp->att >= 21) {  // インパルス応答と窓関数を計算
    for (j = 0; j <= (fp->n / 2); j++, hp++) {
      fm = (double)(2 * j) / (double)fp->n;
      win = I0(alpha * sqrt(1.0 - (fm * fm))) / I0(alpha);
      if (!j) {
        *hp = fp->fc * 2.0 / fp->fs;
      } else {
        *hp = (1.0 / (PI * (double)j)) * sin((double)j * sum) * win;
      }
    }
  } else {  // インパルス応答のみ計算
    for (j = 0; j <= (fp->n / 2); j++, hp++) {
      if (!j) {
        *hp = fp->fc * 2.0 / fp->fs;
      } else {
        *hp = (1.0 / (PI * (double)j)) * sin((double)j * sum);
      }
    }
  }
  hp = fp->hp;
  sum = *hp++;
  for (j = 1; j <= (fp->n / 2); j++, hp++) sum += 2.0 * (*hp);
  hp = fp->hp;
  if (sum > 0.0) {
    for (j = 0; j <= (fp->n / 2); j++, hp++) (*hp) /= sum;
  }

  // 周波数変換

  if (fp->typ == ffHPF) {
    hp = fp->hp;
    for (j = 0; j <= (fp->n / 2); j++, hp++) (*hp) *= cos((double)j * PI);
  } else if (fp->typ != ffLPF) {
    w0 = PI * (fp->fcl + fp->fch) / fp->fs;
    if (fp->typ == ffBPF) {
      hp = fp->hp;
      for (j = 0; j <= (fp->n / 2); j++, hp++)
        (*hp) *= 2.0 * cos((double)j * w0);
    } else {
      hp = fp->hp;
      *hp = 1.0 - (2.0 * (*hp));
      for (hp++, j = 1; j <= (fp->n / 2); j++, hp++)
        (*hp) *= -2.0 * cos((double)j * w0);
    }
  }
  for (m = fp->n / 2, hp = &fp->hp[m], j = m; j >= 0; j--, hp--) {
    *HP++ = (*hp) * fp->gain;
  }
  for (hp = &fp->hp[1], j = 1; j <= (fp->n / 2); j++, hp++) {
    *HP++ = (*hp) * fp->gain;
  }
}

//---------------------------------------------------------------------------
// ＦＩＲフィルタ（ヒルベルト変換フィルタ）の設計
//
void MakeHilbert(double *H, int N, double fs, double fc1, double fc2) {
  int L = N / 2;
  double T = 1.0 / fs;

  double W1 = 2 * PI * fc1;
  double W2 = 2 * PI * fc2;

  // 2*fc2*T*SA((n-L)*W2*T) - 2*fc1*T*SA((n-L)*W1*T)

  double w;
  int n;
  double x1, x2;
  for (n = 0; n <= N; n++) {
    if (n == L) {
      x1 = x2 = 0.0;
    } else if ((n - L)) {
      x1 = ((n - L) * W1 * T);
      x1 = cos(x1) / x1;
      x2 = ((n - L) * W2 * T);
      x2 = cos(x2) / x2;
    } else {
      x1 = x2 = 1.0;
    }
    w = 0.54 - 0.46 * cos(2 * PI * n / (N));
    H[n] = -(2 * fc2 * T * x2 - 2 * fc1 * T * x1) * w;
  }

  if (N < 8) {
    w = 0;
    for (n = 0; n <= N; n++) {
      w += fabs(H[n]);
    }
    if (w) {
      w = 1.0 / w;
      for (n = 0; n <= N; n++) {
        H[n] *= w;
      }
    }
  }
}

//---------------------------------------------------------------------
// 周波数特性グラフ（フィルタスレッド内でコールしてはいけない）
//
//	H(ejωT) = [Σ0]Hm cos(mωT) - j[Σ1]Hm sin(mωT)
//
void MakeIIR(double *A, double *B, double fc, double fs, int order, int bc,
             double rp) {
  double w0, wa, u, zt, x;
  int j, n;

  if (bc) {  // チェビシフ
    u = 1.0 / double(order) * asinh(1.0 / sqrt(pow(10.0, 0.1 * rp) - 1.0));
  }
  wa = tan(PI * fc / fs);
  w0 = 1.0;
  n = (order & 1) + 1;
  double *pA = A;
  double *pB = B;
  double d1, d2;
  for (j = 1; j <= order / 2; j++, pA += 3, pB += 2) {
    if (bc) {  // チェビシフ
      d1 = sinh(u) * cos(n * PI / (2 * order));
      d2 = cosh(u) * sin(n * PI / (2 * order));
      w0 = sqrt(d1 * d1 + d2 * d2);
      zt = sinh(u) * cos(n * PI / (2 * order)) / w0;
    } else {  // バターワース
      w0 = 1.0;
      zt = cos(n * PI / (2 * order));
    }
    pA[0] = 1 + wa * w0 * 2 * zt + wa * w0 * wa * w0;
    pA[1] = -2 * (wa * w0 * wa * w0 - 1) / pA[0];
    pA[2] = -(1.0 - wa * w0 * 2 * zt + wa * w0 * wa * w0) / pA[0];
    pB[0] = wa * w0 * wa * w0 / pA[0];
    pB[1] = 2 * pB[0];
    n += 2;
  }
  if (bc && !(order & 1)) {
    x = pow(1.0 / pow(10.0, rp / 20.0), 1 / double(order / 2));
    pB = B;
    for (j = 1; j <= order / 2; j++, pB += 2) {
      pB[0] *= x;
      pB[1] *= x;
    }
  }
  if (order & 1) {
    if (bc) w0 = sinh(u);
    j = (order / 2);
    pA = A + (j * 3);
    pB = B + (j * 2);
    pA[0] = 1 + wa * w0;
    pA[1] = -(wa * w0 - 1) / pA[0];
    pB[0] = wa * w0 / pA[0];
    pB[1] = pB[0];
  }
}

//---------------------------------------------------------------------------
CIIR::CIIR() {
  m_order = 0;
  A = new double[IIRMAX * 3];
  B = new double[IIRMAX * 2];
  Z = new double[IIRMAX * 2];
  memset(A, 0, sizeof(double[IIRMAX * 3]));
  memset(B, 0, sizeof(double[IIRMAX * 2]));
  memset(Z, 0, sizeof(double[IIRMAX * 2]));
}

CIIR::~CIIR() {
  if (A != NULL) delete[] A;
  if (B != NULL) delete[] B;
  if (Z != NULL) delete[] Z;
}

void CIIR::Clear(void) { memset(Z, 0, sizeof(double[IIRMAX * 2])); }

void CIIR::MakeIIR(double fc, double fs, int order, int bc, double rp) {
  m_order = order;
  m_bc = bc;
  m_rp = rp;
  ::MakeIIR(A, B, fc, fs, order, bc, rp);
}

double CIIR::Do(double d) {
  double *pA = A;
  double *pB = B;
  double *pZ = Z;
  double o;
  for (int i = 0; i < m_order / 2; i++, pA += 3, pB += 2, pZ += 2) {
    d += pZ[0] * pA[1] + pZ[1] * pA[2];
    o = d * pB[0] + pZ[0] * pB[1] + pZ[1] * pB[0];
    pZ[1] = pZ[0];
    if (fabs(d) < 1e-37) d = 0.0;
    pZ[0] = d;
    d = o;
  }
  if (m_order & 1) {
    d += pZ[0] * pA[1];
    o = d * pB[0] + pZ[0] * pB[0];
    if (fabs(d) < 1e-37) d = 0.0;
    pZ[0] = d;
    d = o;
  }
  return d;
}

//---------------------------------------------------------------------------
// CFIR2クラス
CFIR2::CFIR2() {
  m_pZ = NULL;
  m_pH = NULL;
  m_pZP = NULL;
  m_W = 0;
  m_Tap = 0;
}

//---------------------------------------------------------------------------
CFIR2::~CFIR2() {
  if (m_pZ) delete[] m_pZ;
  if (m_pH) delete[] m_pH;
}
//---------------------------------------------------------------------------
void __fastcall CFIR2::Create(int tap) {
  if (!tap) {
    if (m_pZ) delete[] m_pZ;
    m_pZ = NULL;
  } else if ((m_Tap != tap) || !m_pZ) {
    if (m_pZ) delete[] m_pZ;
    m_pZ = new double[(tap + 1) * 2];
    memset(m_pZ, 0, sizeof(double) * (tap + 1) * 2);
    m_W = 0;
  }
  m_Tap = tap;
  m_TapHalf = tap / 2;
}
//---------------------------------------------------------------------------
void __fastcall CFIR2::Create(int tap, int type, double fs, double fcl,
                              double fch, double att, double gain) {
  if ((m_Tap != tap) || !m_pZ || !m_pH) {
    if (m_pZ) delete[] m_pZ;
    m_pZ = new double[(tap + 1) * 2];
    memset(m_pZ, 0, sizeof(double) * (tap + 1) * 2);
    if (m_pH) delete[] m_pH;
    m_pH = new double[tap + 1];
    m_W = 0;
  }
  m_Tap = tap;
  m_TapHalf = tap / 2;
  ::MakeFilter(m_pH, tap, type, fs, fcl, fch, att, gain);
}
//---------------------------------------------------------------------------
void __fastcall CFIR2::Clear(void) {
  if (m_pZ) memset(m_pZ, 0, sizeof(double) * (m_Tap + 1) * 2);
}
//---------------------------------------------------------------------------
double __fastcall CFIR2::Do(double d) {
  double *dp1 = &m_pZ[m_W + m_Tap + 1];
  m_pZP = dp1;
  *dp1 = d;
  m_pZ[m_W] = d;
  d = 0;
  double *hp = m_pH;
  for (int i = 0; i <= m_Tap; i++) {
    d += (*dp1--) * (*hp++);
  }
  m_W++;
  if (m_W > m_Tap) m_W = 0;
  return d;
}
//---------------------------------------------------------------------------
double __fastcall CFIR2::Do(double d, double *hp) {
  double *dp1 = &m_pZ[m_W + m_Tap + 1];
  m_pZP = dp1;
  *dp1 = d;
  m_pZ[m_W] = d;
  d = 0;
  for (int i = 0; i <= m_Tap; i++) {
    d += (*dp1--) * (*hp++);
  }
  m_W++;
  if (m_W > m_Tap) m_W = 0;
  return d;
}
//---------------------------------------------------------------------------
double __fastcall CFIR2::Do(double *hp) {
  double d = 0;
  double *dp = m_pZP;
  for (int i = 0; i <= m_Tap; i++) {
    d += (*dp--) * (*hp++);
  }
  return d;
}
//---------------------------------------------------------------------------
void __fastcall CFIR2::Do(double &d, double &j, double *hp) {
  double *dp1 = &m_pZ[m_W + m_Tap + 1];
  m_pZP = dp1;
  *dp1 = d;
  m_pZ[m_W] = d;
  double dd = 0;
  for (int i = 0; i <= m_Tap; i++) {
    dd += (*dp1--) * (*hp++);
  }
  j = dd;
  d = m_pZ[m_W + m_TapHalf + 1];
  m_W++;
  if (m_W > m_Tap) m_W = 0;
}
