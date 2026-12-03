//! Framing helpers layered on top of any async byte stream.
//!
//! The codec itself lives in `sparkdrop-proto`; this module only moves whole
//! frames in and out of TLS connections. Reads validate the header limit
//! before allocating the payload buffer.

use sparkdrop_proto::{ControlMessage, Frame, FrameHeader, HEADER_LEN};
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

use crate::NetError;

/// Read exactly one frame.
pub async fn read_frame<R>(reader: &mut R) -> Result<Frame, NetError>
where
    R: AsyncRead + Unpin,
{
    let mut header = [0_u8; HEADER_LEN];
    reader.read_exact(&mut header).await.map_err(NetError::Io)?;
    let parsed = FrameHeader::parse(&header)?;
    let mut payload = vec![0_u8; parsed.payload_len as usize];
    reader
        .read_exact(&mut payload)
        .await
        .map_err(NetError::Io)?;
    Ok(Frame {
        header: parsed,
        payload,
    })
}

/// Write one frame and flush it.
pub async fn write_frame<W>(writer: &mut W, frame: &Frame) -> Result<(), NetError>
where
    W: AsyncWrite + Unpin,
{
    writer
        .write_all(&frame.header.to_bytes())
        .await
        .map_err(NetError::Io)?;
    writer
        .write_all(&frame.payload)
        .await
        .map_err(NetError::Io)?;
    writer.flush().await.map_err(NetError::Io)
}

/// Encode and send a control message.
pub async fn write_control<W>(writer: &mut W, message: &ControlMessage) -> Result<(), NetError>
where
    W: AsyncWrite + Unpin,
{
    let payload = message.encode()?;
    let frame = Frame::new(message.frame_type(), 0, 0, 0, payload)?;
    write_frame(writer, &frame).await
}

/// Read one frame and decode it as a control message.
pub async fn read_control<R>(reader: &mut R) -> Result<ControlMessage, NetError>
where
    R: AsyncRead + Unpin,
{
    let frame = read_frame(reader).await?;
    Ok(ControlMessage::decode(&frame.payload)?)
}
