"""Integration boundary for a future learned model. NOTHING here is implemented or trained.

To add a TensorFlow Lite model, SHAP or LIME you first need what does not exist yet:
  1. consented, labelled, representative data (with clinical outcomes) from the target population,
  2. clinical and ethics review, fairness checks across languages, ages, education and devices,
  3. calibration and prospective validation, with reported error rates and confidence intervals.
Until then ONLY the transparent baseline in baseline.py may be used, and no accuracy figure may be claimed.
"""
from __future__ import annotations

from typing import Protocol

from app.ai.baseline import FEATURE_NAMES


class ModelUnavailable(RuntimeError):
    pass


class ExplainableModel(Protocol):
    """Contract a future model must satisfy. `features` use FEATURE_NAMES in this order."""

    name: str
    version: str
    validated: bool  # must stay False until real clinical validation has been completed

    def predict(self, features: list[float]) -> float: ...

    def explain(self, features: list[float]) -> dict[str, float]:
        """Per-feature contributions (e.g. from SHAP or LIME)."""
        ...


class UnavailableModel:
    name = "none"
    version = "0"
    validated = False

    def predict(self, features: list[float]) -> float:
        raise ModelUnavailable("No trained model exists. Only the transparent baseline is available.")

    def explain(self, features: list[float]) -> dict[str, float]:
        raise ModelUnavailable("No trained model exists, so there is nothing to explain with SHAP or LIME.")


def active_model() -> ExplainableModel:
    return UnavailableModel()  # type: ignore[return-value]


__all__ = ["FEATURE_NAMES", "ExplainableModel", "ModelUnavailable", "UnavailableModel", "active_model"]
