{ config, ... }: {
  mcp = {
    context7 = {
      type = "remote";
      url = "https://mcp.context7.com/mcp";
      headers.Authorization = "Bearer {file:${config.sops.secrets."opencode/context7-api-key".path}}";
    };
  };

  sops = {
    "opencode/context7-api-key" = { sopsFile = ../../../../../../secrets/opencode.yaml; };
  };
}