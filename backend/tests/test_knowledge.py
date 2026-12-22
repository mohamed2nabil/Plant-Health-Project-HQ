import asyncio

from app.schemas.assistant import AssistantChatRequest
from app.services.ai_provider.base import AIProvider
from app.services.assistant_service import AssistantService
from app.services.knowledge_base_service import KnowledgeBaseService


class CapturingProvider(AIProvider):
    provider_name = "capture"

    def __init__(self) -> None:
        self.messages = []

    async def complete(self, messages):
        self.messages = list(messages)
        return "Safe reply."


def run_assistant(request, knowledge_base=None):
    provider = CapturingProvider()
    service = AssistantService(provider, knowledge_base)
    reply = asyncio.run(service.chat(request))
    return reply, provider.messages[0].content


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


def test_assistant_injects_knowledge_base_for_matched_label():
    kb = KnowledgeBaseService()
    request = AssistantChatRequest(
        message="How do I treat this?",
        language="en",
        context={
            "crop": "Tomato",
            "disease": "Tomato___Early_blight",
            "disease_id": "Tomato___Early_blight",
            "confidence": 0.9,
        },
    )

    reply, system_prompt = run_assistant(request, kb)

    assert reply.reply == "Safe reply."
    assert "Agricultural knowledge base information:" in system_prompt
    assert '"id": "tomato_early_blight"' in system_prompt
    assert "Do not invent missing facts." in system_prompt


def test_assistant_handles_unmatched_label_without_inventing_guidance():
    kb = KnowledgeBaseService()
    request = AssistantChatRequest(
        message="How do I treat this?",
        language="en",
        context={
            "crop": "Tomato",
            "disease": "Unknown___Leaf_condition",
            "disease_id": "unknown_leaf_condition",
            "confidence": 0.6,
        },
    )

    _, system_prompt = run_assistant(request, kb)

    assert "Agricultural knowledge base information:" not in system_prompt
    assert "No knowledge-base entry matched this detection." in system_prompt
    assert "Do not invent disease-specific facts" in system_prompt


def test_assistant_works_without_knowledge_base():
    request = AssistantChatRequest(message="Hello", language="en")

    reply, system_prompt = run_assistant(request, None)

    assert reply.reply == "Safe reply."
    assert "knowledge base" not in system_prompt.lower()