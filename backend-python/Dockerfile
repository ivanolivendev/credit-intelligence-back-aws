FROM python:3.11-slim
RUN useradd --system --uid 10001 --create-home credit
WORKDIR /app
COPY pyproject.toml ./
RUN pip install --no-cache-dir .
COPY src ./src
USER 10001
ENV PYTHONPATH=/app/src
EXPOSE 8000
CMD ["uvicorn", "intelligence.api:app", "--host", "0.0.0.0", "--port", "8000"]
