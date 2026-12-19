from app.services.knowledge_base_service import KnowledgeBaseService


def test_load_all_diseases():
    kb = KnowledgeBaseService()

    diseases = kb.get_all_diseases()

    assert len(diseases) == 26


def test_find_disease_by_id():
    kb = KnowledgeBaseService()

    disease = kb.get_disease("tomato_early_blight")

    assert disease is not None
    assert disease["id"] == "tomato_early_blight"


def test_find_disease_by_class_label():
    kb = KnowledgeBaseService()

    disease = kb.get_disease("Tomato___Early_blight")

    assert disease is not None
    assert disease["id"] == "tomato_early_blight"


def test_search_is_case_insensitive():
    kb = KnowledgeBaseService()

    disease = kb.get_disease("TOMATO___EARLY_BLIGHT")

    assert disease is not None


def test_empty_search_returns_none():
    kb = KnowledgeBaseService()

    assert kb.get_disease("") is None


def test_unknown_disease_returns_none():
    kb = KnowledgeBaseService()

    assert kb.get_disease("unknown_disease") is None