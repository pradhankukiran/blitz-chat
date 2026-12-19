defmodule BlitzChat.Storage do
  @moduledoc """
  Stores uploaded attachments in S3 when `S3_BUCKET` is configured, with a local
  static fallback for development and single-node deployments.
  """

  def store(binary, filename, content_type) do
    key = "uploads/#{Ecto.UUID.generate()}#{safe_extension(filename)}"

    case System.get_env("S3_BUCKET") do
      bucket when is_binary(bucket) and bucket != "" ->
        store_s3(bucket, key, binary, content_type)

      _ ->
        store_local(key, binary)
    end
  end

  defp store_s3(bucket, key, binary, content_type) do
    opts = [content_type: content_type, acl: :public_read]

    case ExAws.S3.put_object(bucket, key, binary, opts) |> ExAws.request() do
      {:ok, _response} -> {:ok, public_url(bucket, key)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp store_local(key, binary) do
    path = Application.app_dir(:blitz_chat, "priv/static/#{key}")
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, binary)
    {:ok, "/#{key}"}
  end

  defp public_url(bucket, key) do
    case System.get_env("S3_PUBLIC_BASE_URL") do
      base when is_binary(base) and base != "" ->
        String.trim_trailing(base, "/") <> "/" <> key

      _ ->
        region = System.get_env("AWS_REGION", "us-east-1")
        "https://#{bucket}.s3.#{region}.amazonaws.com/#{key}"
    end
  end

  defp safe_extension(filename) do
    ext = Path.extname(filename || "") |> String.downcase()
    if Regex.match?(~r/^\.[a-z0-9]{1,8}$/, ext), do: ext, else: ""
  end
end
