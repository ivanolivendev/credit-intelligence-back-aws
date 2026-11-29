import uuid
from time import perf_counter

from fastapi import FastAPI, HTTPException, Request, Response
from opentelemetry import trace
from opentelemetry.propagate import extract
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

from intelligence.service import ExtractionService, InMemoryObjectStore

app = FastAPI(title="Intelligence Service", version="v1")
service = ExtractionService(InMemoryObjectStore())
HTTP_REQUESTS = Counter(
    "intelligence_http_requests_total",
    "HTTP requests handled by the Intelligence Service",
    ("method", "path", "status"),
)
HTTP_REQUEST_DURATION = Histogram(
    "intelligence_http_request_duration_seconds",
    "HTTP request duration in seconds",
    ("method", "path"),
)
TRACER = trace.get_tracer("credit-intelligence.intelligence")


@app.middleware("http")
async def observe_request(request: Request, call_next):
    correlation_id = request.headers.get("X-Correlation-Id") or uuid.uuid4().hex
    started = perf_counter()
    with TRACER.start_as_current_span("intelligence.http.request", context=extract(request.headers)) as span:
        try:
            response = await call_next(request)
        except Exception:
            HTTP_REQUESTS.labels(request.method, _metric_path(request), "500").inc()
            raise
        response.headers["X-Correlation-Id"] = correlation_id
        traceparent = request.headers.get("traceparent")
        if traceparent:
            response.headers["traceparent"] = traceparent
        path = _metric_path(request)
        span.set_attribute("http.request.method", request.method)
        span.set_attribute("http.route", path)
        span.set_attribute("http.response.status_code", response.status_code)
        HTTP_REQUESTS.labels(request.method, path, str(response.status_code)).inc()
        HTTP_REQUEST_DURATION.labels(request.method, path).observe(perf_counter() - started)
        return response


def _metric_path(request: Request) -> str:
    route = request.scope.get("route")
    return getattr(route, "path", "unmatched")


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "UP"}


@app.get("/metrics", include_in_schema=False)
def metrics() -> Response:
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.post("/local/extractions")
def extraction(request: dict) -> dict:
    try:
        return service.process(request)
    except (KeyError, TypeError) as error:
        raise HTTPException(status_code=400, detail="invalid extraction request") from error
