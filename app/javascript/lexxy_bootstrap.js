import * as Lexxy from "lexxy"
import CommentImagePreviewExtension from "comment_image_preview"
import CommentMentionsExtension from "comment_mentions"

Lexxy.configure({ global: { extensions: [CommentImagePreviewExtension, CommentMentionsExtension] } })
