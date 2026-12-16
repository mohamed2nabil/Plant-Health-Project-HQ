"""Service for loading and searching the agricultural knowledge base."""

import json
from pathlib import Path
from typing import Any


class KnowledgeBaseService:
    def __init__(self) -> None:
        # Project path: backend/knowledge_base/diseases.json
        backend_dir = Path(__file__).resolve().parents[2]
        self.file_path = backend_dir / "knowledge_base" / "diseases.json"

        self.diseases = self._load_diseases()

    def _load_diseases(self) -> list[dict[str, Any]]:
        if not self.file_path.exists():
            raise FileNotFoundError(
                f"Knowledge base file not found: {self.file_path}"
            )

        with self.file_path.open("r", encoding="utf-8") as file:
            data = json.load(file)

        diseases = data.get("diseases")

        if not isinstance(diseases, list):
            raise ValueError(
                "Invalid knowledge base format: 'diseases' must be a list."
            )

        return diseases

    def get_disease(self, identifier: str) -> dict[str, Any] | None:
        """Find a disease by ID or exact class label."""
        identifier = identifier.strip().casefold()

        if not identifier:
            return None

        for disease in self.diseases:
            disease_id = str(disease.get("id", "")).casefold()
            class_label = str(disease.get("class_label", "")).casefold()

            if identifier in (disease_id, class_label):
                return disease

        return None

    def get_all_diseases(self) -> list[dict[str, Any]]:
        """Return all disease records."""
        return self.diseases