from fastapi import FastAPI, HTTPException

from intelligence.service import ExtractionService, InMemoryObjectStore

app = FastAPI(title="Intelligence Service", version="v1")
service = ExtractionService(InMemoryObjectStore())


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "UP"}


@app.post("/local/extractions")
def extraction(request: dict) -> dict:
    try:
        return service.process(request)
    except (KeyError, TypeError) as error:
        raise HTTPException(status_code=400, detail="invalid extraction request") from error
