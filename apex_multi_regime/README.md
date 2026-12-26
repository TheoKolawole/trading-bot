# `apex_multi_regime` — ApexMultiRegime_EA (v2.30) & ApexPortfolio_EA (v1.11)

Multi-regime and consolidated `TP > SL` multi-asset Expert Advisors engineered for `Exness-MT5Trial9` without partial closes (`0` partial closes, `InpAllowLiveTrading=false` safety lock, **52 presets total**: `37` `ApexMultiRegime_EA` presets `750600–750636` and `15` `ApexPortfolio_EA` presets `750700–750714`).

## Frozen Option B IS Portfolio Sleeves (Locked)
- **`amr_gold_18_21_wpr80_rr23.set`** (`750635`, `ApexMultiRegime_EA`): `XAUUSDm` (`H1`, `18–21 UTC`), `D1 EMA(20) > EMA(50)` + `H1 WPR(10) < -80 / > -20` + `H1 ADX(14) <= 35`, `SL=1.5×ATR`, `TP=3.45×ATR` (`2.30R`), zero BE/early exit, `0.25%` risk.
- **`amr_jp225_d1_pure_rr22.set`** (`750621`, `ApexMultiRegime_EA`): `JP225m` (`D1` eval, `Swap=0.00`), long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 10`, `MaxPositions=1`, `SL=1.5×D1 ATR`, `TP=3.3×D1 ATR` (`2.20R`), zero BE/early exit, `0.25%` risk.

*(Locked IS portfolio combined with Tracks A & B: `PF=2.0241`, `11.55 trades/mo`, `Payoff=2.3076`, `EqDD=2.23%`, `BalDD=1.48%`.)*

## `ApexMultiRegime_EA.mq5` Sleeves & Presets (37 Presets, Magic `750600–750636`)

| Preset | Magic | Sleeve | Universe / TF | Core Logic & Risk |
|---|---|---|---|---|
| `amr_gold_rebound.set` | `750600` | `AMR_XAU_REBOUND` *(Reworked TP > SL)* | `XAUUSDm` (`H1`) | 19–21 UTC `D1 EMA(50)` trend + slope + `H1 WPR(10) < -75 / > -25`, `SL=1.5×ATR`, `TP=2.4×ATR` (`1.60R`), `InpXAUUseRSI2Exit=false` (no sub-1R exit), `0.28%` risk |
| `amr_indices_d1.set` | `750601` | `AMR_IDX_D1` | `US30m, US500m, USTECm, JP225m` (`D1` eval) | Long-only `D1 Close > EMA(200)`, `EMA(50)` rising, `D1 RSI(2) < 10`, `SL=1.5×D1 ATR`, `TP=2.4×D1 ATR` (`1.60R`, `TP > SL`), `BE=0`, `InpIdxD1UseSMA5Exit=false`, `0.34%` risk |
| `amr_vol_mr.set` | `750602` | `AMR_VOL_MR` *(Retired/Excluded)* | 15 non-JPY FX + `XAUUSDm, UKOILm, USOILm` (`H1` eval) | Closed-`D1` Wilder `ATR(14)/ATR(100) <= 1.00`, off-session hours, `TP=0.80×SL` *(violates `TP > SL`)*, `0.26%` risk |
| `amr_fx_cspb.set` | `750603` | `AMR_FX_CS_PB` *(Retired/Excluded)* | 20 low-spread FX pairs (`SP25`) fed by all 26 FX (`H1` eval) | Closed-`D1` cross-currency strength, `TP=0.80×SL` *(violates `TP > SL`)*, `0.32%` risk |
| `amr_gold_h1_rr.set` | `750604` | `AMR_XAU_REBOUND` *(TP > SL H1)* | `XAUUSDm` (`H1`, `07–21 UTC`) | `D1 EMA(50)` trend + slope + `H1 WPR(10) < -80 / > -20` + `H1` confirmation candle, `SL=1.6×ATR`, `TP=2.88×ATR` (`1.80R`), `0.25%` risk |
| `amr_indices_d1_curated.set` | `750605` | `AMR_IDX_D1` *(Curated TP > SL)* | `JP225m, US30m, US500m, DE40m` (`D1` eval) | Long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 10`, `MaxPositions=2`, `SL=1.5×D1 ATR`, `TP=2.7×D1 ATR` (`1.80R`), `0.22%` risk |
| `amr_cspb_rr.set` | `750606` | `AMR_FX_CS_PB` *(TP > SL H1)* | 12 core FX pairs (`06–19 UTC`) | `|D1 CS[B]-CS[Q]| >= 1.25`, `H1 RSI(14) <= 35 / >= 65` + `H1` confirm candle + `H1 ADX >= 18`, `SL=1.8×H1 ATR`, `TP=3.24×H1 ATR` (`1.80R`), `InpCSPBUseDynExit=false`, `0.22%` risk |
| `amr_idx_h4_rr.set` | `750607` | `AMR_IDX_H4` *(TP > SL H4)* | `JP225m, US30m, US500m, USTECm, DE40m` (`H4` eval) | Long-only `H4 Close > EMA(50) > EMA(200)`, `H4 ADX >= 18`, `H4 RSI(2) < 12` or `WPR(10) < -85` + `H4` confirm candle, `MaxPositions=2`, `SL=1.6×H4 ATR`, `TP=2.88×H4 ATR` (`1.80R`), `0.22%` risk |
| `amr_gold_rebound_v2.set` | `750608` | `AMR_XAU_REBOUND` *(TP > SL v2)* | `XAUUSDm` (`H1`, `19–21 UTC`) | `D1 EMA(50)` trend + slope + `H1 WPR(10) < -80 / > -20` + `H1` confirm bar, `SL=1.5×ATR`, `TP=3.0×ATR` (`2.00R`), `0.25%` risk |
| `amr_gold_rr2.set` | `750609` | `AMR_XAU_REBOUND` *(TP > SL 2.0R)* | `XAUUSDm` (`H1`, `19–21 UTC`) | `D1 EMA(50)` trend + slope + `H1 WPR(10) < -78 / > -22` (no confirm bar), `SL=1.5×ATR`, `TP=3.0×ATR` (`2.00R`), `0.25%` risk |
| `amr_indices_d1_top2.set` | `750610` | `AMR_IDX_D1` *(Top-2 2.0R)* | `JP225m, US30m` (`D1` eval) | Long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 10`, `MaxPositions=2`, `SL=1.5×D1 ATR`, `TP=3.0×D1 ATR` (`2.00R`), `0.22%` risk |
| `amr_metals_rebound.set` | `750611` | `AMR_XAU_REBOUND` *(Multi-Metals)* | `XAUUSDm, XAUEURm, XAUGBPm, XAUAUDm, XAGUSDm` (`H1`, `19–21 UTC`) | `D1 EMA(50)` trend + slope + `H1 WPR(10) < -75 / > -25`, `SL=1.5×ATR`, `TP=2.55×ATR` (`1.70R`), `MaxGlobal=3`, `0.20%` risk |
| `amr_gold_be_rr.set` | `750612` | `AMR_XAU_REBOUND` *(>1R BE)* | `XAUUSDm` (`H1`, `19–21 UTC`) | `D1 EMA(50)` trend + slope + `H1 WPR(10) < -75 / > -25`, `SL=1.5×ATR`, `TP=3.0×ATR` (`2.00R`), `BETrig=1.30R -> +0.35R`, `0.25%` risk |
| `amr_fx_wpr_rebound.set` | `750613` | `AMR_XAU_REBOUND` *(FX WPR)* | 9 FX pairs (`H1`, `07–21 UTC`) | `D1 EMA(50)` + `H1 WPR(10) < -80 / > -20` + `H1` confirm bar + `H1 ADX >= 20`, `SL=1.5×ATR`, `TP=2.7×ATR` (`1.80R`), `MaxPerCcy=2`, `MaxGlobal=5`, `0.18%` risk |
| `amr_idx_d1_all.set` | `750614` | `AMR_IDX_D1` *(9-Index 1.90R)* | `JP225m, US30m, US500m, USTECm, DE30m, AUS200m, UK100m, FR40m, STOXX50m` (`D1`) | Long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 10`, `MaxPositions=3`, `SL=1.5×D1 ATR`, `TP=2.85×D1 ATR` (`1.90R`), `0.18%` risk |
| `amr_gold_be_tight.set` | `750615` | `AMR_XAU_REBOUND` *(EMA20>50 + Tight BE)* | `XAUUSDm` (`H1`, `19–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-78/>-22`, `SL=1.5×ATR`, `TP=3.0×ATR` (`2.00R`), `BETrig=1.35R -> +0.50R`, `0.25%` risk |
| `amr_xau_gbp_rebound.set` | `750616` | `AMR_XAU_REBOUND` *(Gold USD+GBP)* | `XAUUSDm, XAUGBPm` (`H1`, `19–21 UTC`) | `D1 EMA(50)` + `H1 WPR(10)<-75/>-25`, `SL=1.5×ATR`, `TP=3.0×ATR` (`2.00R`), `BETrig=1.30R -> +0.40R`, `MaxGlobal=2`, `0.22%` risk |
| `amr_fx_nyclose_wpr.set` | `750617` | `AMR_XAU_REBOUND` *(FX NY-Close)* | 7 FX pairs (`H1`, `19–21 UTC`) | `D1 EMA(50)` + `H1 WPR(10)<-80/>-20` + `H1` confirm bar + `OnlyOnePerDay`, `SL=1.5×ATR`, `TP=2.7×ATR` (`1.80R`), `BETrig=1.30R -> +0.35R`, `MaxPerCcy=2`, `MaxGlobal=4`, `0.18%` risk |
| `amr_gold_pure_rr22.set` | `750618` | `AMR_XAU_REBOUND` *(Pure 2.20R)* | `XAUUSDm` (`H1`, `19–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-78/>-22`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), zero BE/early exit, `0.25%` risk |
| `amr_gold_pure_conf_rr22.set` | `750619` | `AMR_XAU_REBOUND` *(Pure 2.20R Conf)* | `XAUUSDm` (`H1`, `19–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-78/>-22` + `H1` confirm bar + `ADX >= 18`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), zero BE/early exit, `0.25%` risk |
| `amr_indices_d1_pure_rr24.set` | `750620` | `AMR_IDX_D1` *(Pure 2.40R)* | `JP225m, US30m` (`D1` eval) | Long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 10`, `MaxPositions=2`, `SL=1.5×D1 ATR`, `TP=3.6×D1 ATR` (`2.40R`), zero BE/early exit, `0.22%` risk |
| **`amr_jp225_d1_pure_rr22.set`** | **`750621`** | **`AMR_IDX_D1` *(IS LOCKED)*** | **`JP225m` (`D1` eval)** | **Long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 10`, `MaxPositions=1`, `SL=1.5×D1 ATR`, `TP=3.3×D1 ATR` (`2.20R`), zero BE/early exit, `0.25%` risk** |
| `amr_gold_19_20_rr22.set` | `750622` | `AMR_XAU_REBOUND` *(19–20 UTC 2.20R)* | `XAUUSDm` (`H1`, `19–20 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-78/>-22`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), zero BE/early exit, `0.25%` risk |
| `amr_gold_wpr82_rr22.set` | `750623` | `AMR_XAU_REBOUND` *(WPR-82 ADX<=38)* | `XAUUSDm` (`H1`, `19–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-82/>-18` + `H1 ADX<=38`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), zero BE/early exit, `0.25%` risk |
| `amr_gold_19_20_rr25.set` | `750624` | `AMR_XAU_REBOUND` *(19–20 UTC 2.50R)* | `XAUUSDm` (`H1`, `19–20 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-80/>-20`, `SL=1.5×ATR`, `TP=3.75×ATR` (`2.50R`), zero BE/early exit, `0.25%` risk |
| `amr_gold_wpr80_17_21_rr22.set` | `750625` | `AMR_XAU_REBOUND` *(17–21 UTC 2.20R)* | `XAUUSDm` (`H1`, `17–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-82/>-18` + `H1 ADX<=38`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), zero BE/early exit, `0.25%` risk |
| `amr_gold_wpr80_allday_conf.set` | `750626` | `AMR_XAU_REBOUND` *(07–21 UTC Conf)* | `XAUUSDm` (`H1`, `07–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-82/>-18` + `ConfirmBar` + `H1 ADX[20,38]`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), `0.25%` risk |
| `amr_jp225_d1_rsi18_rr22.set` | `750627` | `AMR_IDX_D1` *(JP225 RSI<18)* | `JP225m` (`D1` eval) | Long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 18`, `SL=1.5×D1 ATR`, `TP=3.3×D1 ATR` (`2.20R`), zero BE/early exit, `0.25%` risk |
| `amr_gold_18_20_wpr82_rr22.set` | `750628` | `AMR_XAU_REBOUND` *(18–20 UTC 2.20R)* | `XAUUSDm` (`H1`, `18–20 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-82/>-18` + `H1 ADX<=38`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), `0.25%` risk |
| `amr_xag_18_21_wpr82_rr22.set` | `750629` | `AMR_XAU_REBOUND` *(Silver 18–21 UTC)* | `XAGUSDm` (`H1`, `18–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-82/>-18`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), zero BE/early exit, `0.25%` risk |
| `amr_idx_d1_tech_eu_rr22.set` | `750630` | `AMR_IDX_D1` *(Tech/EU/JP 2.20R)* | `JP225m, USTECm, DE30m, UK100m` (`D1`) | Long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 12`, `MaxPositions=2`, `SL=1.5×D1 ATR`, `TP=3.3×D1 ATR` (`2.20R`), `0.25%` risk |
| `amr_gold_17_20_wpr84_rr22.set` | `750631` | `AMR_XAU_REBOUND` *(17–20 UTC WPR-84)* | `XAUUSDm` (`H1`, `17–20 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-84/>-16` + `H1 ADX<=38`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), `0.25%` risk |
| `amr_gold_18_21_wpr82_rr22.set` | `750632` | `AMR_XAU_REBOUND` *(18–21 UTC WPR-82)* | `XAUUSDm` (`H1`, `18–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-82/>-18` + `H1 ADX<=35`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), `0.25%` risk |
| `amr_gold_ny_conf_rr22.set` | `750633` | `AMR_XAU_REBOUND` *(13–21 UTC NY Conf)* | `XAUUSDm` (`H1`, `13–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-82/>-18` + `ConfirmBar` + `H1 ADX[18,36]`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), `0.25%` risk |
| `amr_gold_17_21_adx35_rr22.set` | `750634` | `AMR_XAU_REBOUND` *(17–21 UTC ADX<=35)* | `XAUUSDm` (`H1`, `17–21 UTC`) | `D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-82/>-18` + `H1 ADX<=35`, `SL=1.5×ATR`, `TP=3.3×ATR` (`2.20R`), `0.25%` risk |
| **`amr_gold_18_21_wpr80_rr23.set`** | **`750635`** | **`AMR_XAU_REBOUND` *(IS LOCKED)*** | **`XAUUSDm` (`H1`, `18–21 UTC`)** | **`D1 EMA(20)>EMA(50)` + `H1 WPR(10)<-80/>-20` + `H1 ADX<=35`, `SL=1.5×ATR`, `TP=3.45×ATR` (`2.30R`), zero BE/early exit, `0.25%` risk** |
| `amr_jp225_rsi14_rr24.set` | `750636` | `AMR_IDX_D1` *(JP225 RSI<14 2.40R)* | `JP225m` (`D1` eval) | Long-only `D1 Close > EMA(50) > EMA(200)`, `D1 RSI(2) < 14`, `MaxPositions=1`, `SL=1.4×D1 ATR`, `TP=3.36×D1 ATR` (`2.40R`), `0.25%` risk |

## `ApexPortfolio_EA.mq5` (`TP > SL` Consolidated Portfolio, 15 Presets, Magic `750700–750714`)

| Preset | Magic | Active Engines | Core Logic & Risk |
|---|---|---|---|
| `ap_full_rr.set` | `750700` | Engines 1, 3 & 5 (Streamlined) | 9 FX `H1` Crossover (`2.0R`) + Gold NY-Close (`1.90R`) + 4-sym Pre-NY M15 Breakout (`USTECm,XAUUSDm,EURJPYm,GBPJPYm`, `2.0R`), `MaxGlobal=6`, `MaxPerCcy=2`, `MaxIdx=2`, `0.20%–0.22%` risk |
| `ap_fx_trend_rr.set` | `750701` | Engine 1 (`AP_FX_TREND_PB`) | 9 FX pairs `H1 EMA(20/50/200)` + `ADX >= 22` + `DI` + `D1 EMA(50)` Cross Only (`AP_TREND_MODE=0`), `2.00R`, `MaxGlobal=5`, `MaxPerCcy=2`, `0.22%` risk |
| `ap_fx_cspb_rr.set` | `750702` | Engine 2 (`AP_FX_CS_PB`) | 20 FX pairs `|D1 CS| >= 1.25` + `H1 RSI14` + confirm + `ADX >= 18`, `1.80R`, `0.22%` risk |
| `ap_gold_idx_rr.set` | `750703` | Engines 3 & 4 (`AP_GOLD_TREND` + `AP_IDX_H4_PB`) | Gold H1 Trend/NY-Close Rebound + Indices H4 Pullback (`MaxIdx=2`), `1.80R`, `0.22%–0.24%` risk |
| `ap_ny_breakout_rr.set` | `750704` | Engine 5 (`AP_NY_BREAKOUT`) | 7 symbols (`USTECm,US30m,JP225m,XAUUSDm,GBPJPYm,EURJPYm,USDJPYm`) `08–13 UTC` M15 Box -> `13–18 UTC` Breakout aligned w/ `H1 EMA200` + `ADX >= 20`, `2.00R`, `0.22%` risk |
| `ap_core_rr.set` | `750705` | Engines 1, 3 & 5 *(Curated Core)* | 7 FX `H1` Cross (`2.0R`) + Gold NY-Close (`1.80R`) + 3-sym Breakout (`USTECm,XAUUSDm,EURJPYm`, `2.0R`), `MaxGlobal=6`, `MaxPerCcy=2`, `0.20%–0.22%` risk |
| `ap_core_nobreakout.set` | `750706` | Engines 1 & 3 *(Core No-Breakout)* | 7 FX `H1` Cross (`2.0R`, `0.22%`) + Gold NY-Close (`1.80R`, `0.24%`), `MaxGlobal=6`, `MaxPerCcy=2` |
| `ap_agrade_rr22.set` | `750707` | Engines 1 & 3 *(A-Grade Pure 2.20R)* | 6 FX `H1` Cross (`USDJPYm,GBPUSDm,EURJPYm,NZDUSDm,CADJPYm,AUDJPYm`, `2.20R`, `0.22%`) + Gold NY-Close (`2.20R`, `0.25%`), `MaxGlobal=6`, `MaxPerCcy=2` |
| `ap_elite_rr22.set` | `750708` | Engines 1 & 3 *(Elite 8-FX + Gold 19-20)* | 8 FX `H1` Cross (`FastSlope+RisingADX+H4Align`, `ADX>=23`, `2.20R`, `0.22%`) + Gold `19–20 UTC` (`D1EMA20>50`, `WPR<-80`, `2.20R`, `0.25%`), `MaxGlobal=6`, `MaxPerCcy=2` |
| `ap_dual_fx_gold_rr22.set` | `750709` | Engines 1 & 3 *(Dual 5-FX + Gold 19-20)* | 5 FX `H1` Cross (`FastSlope+H4Align`, `ADX>=23`, `2.20R`, `0.22%`) + Gold `19–20 UTC` (`D1EMA20>50`, `WPR<-80`, `2.20R`, `0.25%`), `MaxGlobal=6`, `MaxPerCcy=2` |
| `ap_optionb_v1.set` | `750710` | Engines 1 & 3 *(Option B v1, w/ EURJPYm)* | 6 FX `H1` Cross (`FastSlope+H4Align`, `ADX>=23`, `2.20R`, `0.22%`) + Gold `19–21 UTC` (`WPR<-82`, `ADX<=38`, `D1EMA20>50`, `2.20R`, `0.24%`) |
| `ap_optionb_v2_noej.set` | `750711` | Engines 1 & 3 *(Option B v2, No EURJPYm)* | 6 FX `H1` Cross (`USDJPYm,NZDUSDm,GBPUSDm,AUDJPYm,CHFJPYm,USDCADm`, `2.20R`, `0.22%`) + Gold `19–21 UTC` (`WPR<-82`, `ADX<=38`, `2.20R`, `0.24%`) |
| `ap_optionb_v3_idx.set` | `750712` | Engine 4 (`AP_IDX_H4_PB`) | `JP225m,USTECm,DE30m,UK100m` H4 RSI2<12 / WPR<-85 + Confirm + `ADX>=20`, `MaxIdx=2`, `2.20R`, `0.22%` |
| `ap_optionb_v3_top5.set` | `750713` | Engines 1 & 3 *(Option B v3 Top-5)* | 4 FX `H1` Cross (`USDJPYm,NZDUSDm,GBPUSDm,USDCADm`, `2.20R`, `0.22%`) + Gold `18–20 UTC` (`WPR<-82`, `ADX<=38`, `2.20R`, `0.24%`) |
| `ap_optionb_v4_1821.set` | `750714` | Engines 1 & 3 *(Option B v4, 18–21)* | 5 FX `H1` Cross (`USDJPYm,NZDUSDm,GBPUSDm,USDCADm,AUDJPYm`, `2.20R`, `0.22%`) + Gold `18–21 UTC` (`WPR<-82`, `ADX<=35`, `2.20R`, `0.24%`) |

> **Tester Equity Sampling & `TP > SL` Notes:**
> - `ApexMultiRegime_EA.mq5` samples `InpTesterEquityFile` (`time,balance,equity`) on `15m` clock buckets (`(TimeCurrent() / 900) * 900`) with an `OnDeinit` flush for accurate intrabar MTM drawdown aggregation, without altering `AMR_XAU_REBOUND` trade logic.
> - `amr_indices_d1.set` (`750601`) was reworked to strict `TP > SL` (`1.5×ATR` SL / `2.4×ATR` TP, `InpIdxD1UseSMA5Exit=false`); `amr_gold_rebound.set` (`750600`) was unlocked and replaced in the frozen Option B `1:2+ R:R` portfolio by `amr_gold_18_21_wpr80_rr23.set` (`750635`) and `amr_jp225_d1_pure_rr22.set` (`750621`).

## Observed Performance Summary

### 1. 4-Year Python Research (`2022.05.01–2025.12.17`, M15 Bid/Ask + 3x-Wed Swaps + True Hourly MTM DD)
- **Normal Mon–Fri (`CFG2` `18-07`, `b=1.10`, `0.32/0.26/0.28/0.34%`):** `1,016` trades (`23.4/mo`), `WR=88.0%`, `PF=2.24`, `BalDD=1.47%`, `MTM_DD=1.67%` (`22–23 PF=2.30`, `24–25 PF=2.20`).
- **Normal Mon–Fri (`CFG1` `17-07`, `b=1.05`):** `1,169` trades (`26.9/mo`), `WR=86.7%`, `PF=2.09`, `MTM_DD=1.60%`.
- **Friday-Blocked Stress (`CFG1`, `noFri=True` matching Dec 24–25 broker holiday session):** `1,021` trades (`23.5/mo`), `WR=87.9%`, `PF=2.04` (`22–23: 2.04`, `24–25: 2.04`), `MTM_DD=1.68%`.

### 2. MT5 Strategy Tester (`Model=1`, `Exness-MT5Trial9`, Note: terminal `symbols-492081756.dat` synced `2026-12-24 00:16 UTC` marked Fridays `[Market closed]` `rc=10018`, `fri_open=0`)
- **In-Sample Half 1 (`2022.05.01–2023.12.20`, `19.68m`):** `425` pos (`21.60/mo`), `PosWR=88.94%`, `PF=1.8836`, `EqDD=1.70%`, `BalDD=1.50%`, `Net=+$798.32`. (`xau` `PF=2.96`, `cspb` `PF=2.13`, `vol` `PF=1.92`, `idx` `PF=1.14`).
- **In-Sample Half 2 (`2023.12.21–2025.12.20`, `24.00m`):** `487` pos (`20.29/mo`), `PosWR=85.83%`, `PF=1.9693`, `EqDD=2.09%`, `BalDD=1.71%`, `Net=+$1,083.93` (note: `xau` at `0.32%` in parallel run scored `PF=2.28, +$224.64`; `idx` `PF=2.77`).
- **Blind Out-of-Sample (`2025.12.21–2026.12.20`, `12.00m`, zero post-OOS tuning):**
  - `xau` (`Model=1` / `Model=0`): `30` pos (`2.50/mo`), `PosWR=83.33%`, `PF=1.46` / `1.52`, `Net=+$101.65` / `+$116.33`, `EqDD=1.16%` / `1.01%`.
  - `idx` (`Model=1`): `17` pos (`1.42/mo`), `PosWR=88.24%`, `PF=1.84`, `Net=+$80.66`, `EqDD=1.22%`.
  - `vol` (`Model=1`): `87` pos (`7.25/mo`), `PosWR=79.31%`, `PF=0.44`, `Net=-$242.69`, `EqDD=3.20%` (`1` `XAUUSDm` 0.01-lot min-lot fallback loss `-$111.37` + Oil shock `-$114.99`).
  - `cspb` (`Model=1`): `107` pos (`8.92/mo`), `PosWR=73.83%`, `PF=0.69`, `Net=-$147.92`, `EqDD=2.51%` (`15/28` losses `-$185.01` held through locked Fridays over weekends).
  - **Combined 2026 Blind OOS (`Model=1`):** `241` pos (`20.08/mo`), `PosWR=78.01%`, `PF=0.8306`, `Net=-$208.30`, `EqDD=3.40%`, `BalDD=3.26%`.
- **`Model=4` Real-Ticks Limitation:** `Exness-MT5Trial9` only retains `.tkc` tick files starting `2026.01.01` for FX, `2026.05` for `US500m`, and `2026.12` for `USTECm`/`XAUUSDm` (`0%` HQ on pre-2026 runs, and multi-symbol 2026 `Model=4` FX runs failed due to cross history gaps).
