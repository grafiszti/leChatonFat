import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import {
  CallToolRequestSchema,
  ListToolsRequestSchema,
} from "@modelcontextprotocol/sdk/types.js";

const SEARXNG_URL = process.env.SEARXNG_URL || "http://searxng:8080";

const server = new Server(
  { name: "searxng-search", version: "1.0.0" },
  { capabilities: { tools: {} } },
);

server.setRequestHandler(ListToolsRequestSchema, async () => ({
  tools: [
    {
      name: "search",
      description: "Search the web using SearXNG metasearch engine",
      inputSchema: {
        type: "object",
        properties: {
          query: { type: "string", description: "Search query" },
          categories: {
            type: "string",
            description: "Search category (general, news, science, images, videos, etc.)",
          },
          language: {
            type: "string",
            description: "Language code (en, fr, de, pl, etc.)",
          },
        },
        required: ["query"],
      },
    },
  ],
}));

const TIMEOUT_MS = 30_000;

const searchSearXNG = async (query, categories, language) => {
  const params = new URLSearchParams({ q: query, format: "json", categories, language });
  const url = `${SEARXNG_URL}/search?${params}`;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);

  try {
    const response = await fetch(url, { signal: controller.signal });
    if (!response.ok) {
      throw new Error(`SearXNG returned ${response.status}`);
    }
    const data = await response.json();

    return (data.results || []).slice(0, 10).map((r, i) =>
      `${i + 1}. [${r.title}](${r.url})\n   ${(r.content || "").slice(0, 300)}`
    ).join("\n\n") || "No results found.";
  } finally {
    clearTimeout(timer);
  }
};

server.setRequestHandler(CallToolRequestSchema, async (request) => {
  if (request.params.name !== "search") {
    throw new Error(`Unknown tool: ${request.params.name}`);
  }

  const { query, categories = "general", language = "all" } = request.params.arguments ?? {};
  try {
    const text = await searchSearXNG(query, categories, language);
    return { content: [{ type: "text", text }] };
  } catch (err) {
    const text = err.name === "AbortError"
      ? `SearXNG request timed out after ${TIMEOUT_MS / 1000}s`
      : `SearXNG search failed: ${err.message}`;
    return { content: [{ type: "text", text }], isError: true };
  }
});

const transport = new StdioServerTransport();
await server.connect(transport);
