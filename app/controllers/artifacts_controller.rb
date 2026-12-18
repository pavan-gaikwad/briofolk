# @impl GUEST_COLLABORATION.sharing
class ArtifactsController < ApplicationController
  allow_unauthenticated_access

  def show
    artifact = Artifact.locate_public(Artifact.all, params[:id].to_s)
    raise ActiveRecord::RecordNotFound unless artifact && artifact.owner
    if authenticated? && Current.user.studios.exists?(artifact.project.studio_id) && artifact.project.visible_to?(Current.user)
      blob = artifact.file.blob
    else
      guest_session = GuestSession.find_by!(id: cookies.signed[:guest_session_id])
      engagement = guest_session.engagement
      engagement.with_lock do
        guest_session.reload
        raise ActiveRecord::RecordNotFound unless guest_session.expires_at.future? && engagement.live? && artifact.visible_to_guest?(engagement)
        blob = artifact.file.blob
      end
    end
    serve(artifact, blob)
  end

  private
    def serve(artifact, blob)
      raise ActiveRecord::RecordNotFound unless artifact.file.attached?
      if params[:id].to_s != artifact.to_param
        redirect_to artifact_path(artifact, request.query_parameters), status: :found
        return
      end
      download(blob, inline: params[:disposition] == "inline" && artifact.previewable?)
    end

    def download(blob, inline:)
      raise ActiveRecord::RecordNotFound unless blob && blob.service.exist?(blob.key)
      response.headers["X-Content-Type-Options"] = "nosniff"
      options = { filename: blob.filename.to_s, type: "application/octet-stream", disposition: "attachment" }
      if inline
        options.merge!(type: blob.content_type, disposition: "inline")
        response.headers["Content-Security-Policy"] = "sandbox; default-src 'none'; img-src 'self'; object-src 'self'"
      end
      if blob.service.is_a?(ActiveStorage::Service::DiskService)
        send_file blob.service.path_for(blob.key), **options
      else
        send_file_headers! options
        self.response_body = Enumerator.new do |chunks|
          blob.download { |chunk| chunks << chunk }
        end
      end
    rescue ActiveStorage::FileNotFoundError, ActionController::MissingFile, Errno::ENOENT
      raise ActiveRecord::RecordNotFound
    end
end
