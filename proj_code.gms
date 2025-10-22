* =====================================================================
* Seasonal NG Optimizer (ONE FILE, ready to run)
* CSV must have 5 columns IN THIS ORDER:
*   1=Ticker, 2=Year, 3=Month, 4=BDay, 5=Price
* =====================================================================

$set CSVFILE "C:\Users\markm\OneDrive\Documents\GitHub\Mark_McCurdy_EGBN645\prices_y_m_bday.csv"
$set GDXFILE "C:\Users\markm\OneDrive\Documents\GitHub\Mark_McCurdy_EGBN645\prices_y_m_bday.gdx"

* --- CSV -> GDX using COLUMN NUMBERS (robust to header text) ---
* If your CSV is comma-separated (Excel default):
$call csv2gdx "%CSVFILE%" id=PRICES useHeader=Y colSep=, index=1,2,3,4 values=5
$if errorlevel 1 $abort 'csv2gdx failed. Ensure CSV is comma-separated and columns are ordered: Ticker,Year,Month,BDay,Price'

* If your CSV uses semicolons instead, comment the call above and UNcomment this line:
* $call csv2gdx "%CSVFILE%" id=PRICES useHeader=Y colSep=; index=1,2,3,4 values=5

* --- Load domains directly from the data (auto-creates i,y,m,d) ---
Sets i, y, m, d;
Parameter PRICES(i,y,m,d);

$gdxin "%GDXFILE%"
$loaddc PRICES
$gdxin

* Abort early if nothing loaded
Scalar totalData; totalData = sum((i,y,m,d), PRICES(i,y,m,d));
$ifthen (totalData = 0)
  display i, y, m, d, PRICES;
  abort "No data loaded. Check file path, separator (colSep), and column ORDER (Ticker,Year,Month,BDay,Price).";
$endif

* ---------------------------------------------------------------------
* Calendar: last business-day index per (y,m)
* ---------------------------------------------------------------------
Parameter T(y,m) "last business day index present";
T(y,m) = smax(d$(sum(i, PRICES(i,y,m,d)) <> 0), ord(d));  * ord(d) = 1..|d|

* ---------------------------------------------------------------------
* Entry/Exit candidate days (edit if you want different choices)
* ---------------------------------------------------------------------
Sets
    kin  "entry choices" / d1, d3, d5 /
    kout "exit choices"  / d10, d15, dLast /;

Parameter kin_bday(kin)  "entry day number";
kin_bday("d1") = 1;  kin_bday("d3") = 3;  kin_bday("d5") = 5;

Parameter eidx(y,m,kout) "actual exit day index";
eidx(y,m,"d10")   = min(10,  T(y,m));
eidx(y,m,"d15")   = min(15,  T(y,m));
eidx(y,m,"dLast") = T(y,m);

* ---------------------------------------------------------------------
* Build return cube r(i,y,m,kin,kout): enter kin, exit kout (same month)
* ---------------------------------------------------------------------
Parameter r(i,y,m,kin,kout) "monthly return for (i,y,m,kin->kout)";
r(i,y,m,kin,kout) = 0;

Scalar pe, px;
Loop((i,y,m,kin,kout),
  pe = sum(d$(ord(d) = kin_bday(kin)),  PRICES(i,y,m,d));  * entry price
  px = sum(d$(ord(d) = eidx(y,m,kout)), PRICES(i,y,m,d));  * exit price
  If( pe > 0 and px > 0 and eidx(y,m,kout) >= kin_bday(kin),
      r(i,y,m,kin,kout) = px/pe - 1
  );
);

* Ensure we have some returns at all
Scalar rCount; rCount = sum((i,y,m,kin,kout)$ (r(i,y,m,kin,kout) <> 0), 1);
$ifthen (rCount = 0)
  display T, PRICES;
  abort "No nonzero returns built. Check kin/kout vs available BDay coverage in each month.";
$endif

* Valid years (those with any nonzero r)
Set yValid(y);
yValid(y) = yes$(sum((i,m,kin,kout)$ (r(i,y,m,kin,kout) <> 0), 1) > 0);

Scalar Ycount; Ycount = card(yValid);
$ifthen (Ycount = 0)
  abort "No valid years detected after building r().";
$endif

* ---------------------------------------------------------------------
* Optimization (always invested: pick one instrument and one (kin,kout) per month)
* ---------------------------------------------------------------------
Binary Variable
    x(i,m)            "instrument in month m"
    s(kin,kout,m)     "entry/exit in month m";
Variable OBJ;

Equations
    pick_i(m)     "one instrument per month"
    pick_pair(m)  "one entry/exit per month"
    def_obj       "maximize average annual return";

pick_i(m)..        sum(i, x(i,m)) =e= 1;
pick_pair(m)..     sum((kin,kout), s(kin,kout,m)) =e= 1;

def_obj..
  OBJ =e= (1/Ycount) * sum(y$yValid(y),
           sum(m, sum(i, sum((kin,kout),
               x(i,m)*s(kin,kout,m)*r(i,y,m,kin,kout)))));

Model seasonal_inout / all /;
Solve seasonal_inout using mip maximizing OBJ;

* ---------------------------------------------------------------------
* Readout
* ---------------------------------------------------------------------
Parameter Rym(y,m) "monthly return under chosen rule";
Rym(y,m) = sum(i, x.l(i,m)) * sum((kin,kout), s.l(kin,kout,m)*r(i,y,m,kin,kout));

display OBJ.l, x.l, s.l, Rym;
