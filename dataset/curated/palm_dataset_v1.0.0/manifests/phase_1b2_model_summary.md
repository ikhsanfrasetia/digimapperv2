# Phase 1B.2 Pilot Model Summary

* **Best Pilot Architecture:** MobileNetV2-SSD (EXP-01)
* **Input Resolution:** $320\times 320\times 3$ RGB
* **Target Classes:** `0: palm_base`, `1: palm_trunk`
* **Test Performance:**
  * Overall $\text{mAP@50} = 0.8845$ | $\text{mAP@50:95} = 0.5749$
  * `palm_trunk`: $\text{Precision} = 0.9805$ | $\text{Recall} = 0.8428$ | $\text{AP50} = 0.9217$
  * `palm_base`: $\text{Precision} = 0.9628$ | $\text{Recall} = 0.7754$ | $\text{AP50} = 0.8473$
* **Mobile Artifacts:**
  * INT8 Quantized TFLite: `3.38 MB` ($< 4\text{ MB}$ mobile target achieved)
  * FP16 TFLite: `6.12 MB`
