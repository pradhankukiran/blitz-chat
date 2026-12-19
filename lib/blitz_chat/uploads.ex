defmodule BlitzChat.Uploads do
  @moduledoc """
  Optional image resizing using the Image library before storing attachments.
  Falls back to the original bytes if the image cannot be processed.
  """

  @max_dimensions "1200x1200"
  @resizable_types ~w(image/jpeg image/png image/webp)

  def optimize_image(binary, content_type) do
    if content_type in @resizable_types do
      try do
        ext = extension_for(content_type)
        tmp = Path.join(System.tmp_dir!(), "blitz_upload_#{Ecto.UUID.generate()}#{ext}")

        with {:ok, image} <- Image.open(binary),
             {:ok, resized} <- Image.thumbnail(image, @max_dimensions),
             {:ok, _image} <- Image.write(resized, tmp),
             {:ok, data} <- File.read(tmp) do
          File.rm(tmp)
          data
        else
          _ -> binary
        end
      rescue
        _ -> binary
      catch
        _, _ -> binary
      end
    else
      binary
    end
  end

  defp extension_for("image/jpeg"), do: ".jpg"
  defp extension_for("image/png"), do: ".png"
  defp extension_for("image/webp"), do: ".webp"
  defp extension_for(_), do: ".img"
end
