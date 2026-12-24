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
#ifndef firH
#define firH

//---------------------------------------------------------------------------
// Changes for fldigi's headless build: no VCL, no repeater, scopes or
// notch/LMS filters; arrays released with delete[]. See mmsstv.txt.
#include "compat.h"
#define TAPMAX 512

#pragma pack(push, 4)
#define PI 3.1415926535897932384626433832795

enum {
  ffLPF,
  ffHPF,
  ffBPF,
  ffBEF,
  ffUSER,
  ffLMS,
};

typedef struct {
  int n;
  int typ;
  double fs;
  double fcl;
  double fch;
  double att;
  double gain;
  double fc;
  double hp[TAPMAX + 1]; /* 係数配列		*/
} FIR;
void MakeFilter(double *HP, int tap, int type, double fs, double fcl,
                double fch, double att, double gain);
void MakeFilter(double *HP, FIR *fp);
void MakeHilbert(double *H, int N, double fs, double fc1, double fc2);

double __fastcall DoFIR(double *hp, double *zp, double d, int tap);

//---------------------------------------------------------------------------
// ダブルバッファによるFIRフィルタ
class CFIR2 {
 private:
  int m_Tap;
  double *m_pZ;
  double *m_pH;
  double *m_pZP;

  int m_W;
  int m_TapHalf;

 public:
  CFIR2();
  ~CFIR2();
  void __fastcall Create(int tap, int type, double fs, double fcl, double fch,
                         double att, double gain);
  void __fastcall Clear(void);
  void __fastcall Create(int tap);
  double __fastcall Do(double d);
  double __fastcall Do(double d, double *hp);
  double __fastcall Do(double *hp);
  void __fastcall Do(double &d, double &j, double *hp);

  inline double GetHD(int n) { return m_pH[n]; };
  inline double *GetHP(void) { return m_pH; };
  inline int GetTap(void) { return m_Tap; };
};

class CIIRTANK {
 private:
  double z1, z2;

 public:
  double a0;
  double b1, b2;

 public:
  CIIRTANK();
  void SetFreq(double f, double smp, double bw);
  double Do(double d);
};

#define IIRMAX 16
class CIIR {
 private:
  double *Z;

 public:
  double *A;
  double *B;
  int m_order;
  int m_bc;
  double m_rp;
  CIIR();
  ~CIIR();
  void MakeIIR(double fc, double fs, int order, int bc, double rp);
  double Do(double d);
  void Clear(void);
};
#pragma pack(pop)

#endif
