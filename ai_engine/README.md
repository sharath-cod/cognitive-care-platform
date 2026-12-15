# ai_engine

The assessment code that runs in production lives in `backend/app/ai/` (so it ships inside the backend Docker image).
This folder holds what surrounds it:

- `MODEL_CARD.md` - what the baseline does, its limits, and what is required before any learned model.
- `evaluate_synthetic.py` - behaviour check on SIMULATED players. `python ai_engine/evaluate_synthetic.py`
  (writes `EVALUATION_SYNTHETIC.md`). It says nothing about clinical accuracy.

Not present, on purpose: trained models, SHAP or LIME code, accuracy claims. See the model card.
